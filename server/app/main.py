from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
from pathlib import Path

from fastapi import Depends, FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.types import ASGIApp, Message, Receive, Scope, Send

from app.config import Settings, get_settings
from app.deps import current_user
from app.foods import FoodSource, open_food_source
from app.language_model import LanguageModel, open_language_model
from app.raw_archive import RawArchive
from app.routers import auth, backup, coach, custom_foods, foods, goals, meals, raw, sentences, voice
from app.store import Store

MAX_BODY_BYTES = 64 * 1024
MAX_BACKUP_BYTES = 5 * 1024 * 1024
# Instructions and twenty messages to the coach.
MAX_COACH_BYTES = 512 * 1024
# A hundred lines of history, with their visuals and proposals.
MAX_COACH_LOG_BYTES = 5 * 1024 * 1024
# Three megabytes of audio in base64, and the few fields around it.
MAX_VOICE_BYTES = 4 * 1024 * 1024 + 4 * 1024
# The app closes its raw files at one megabyte.
MAX_RAW_BYTES = 5 * 1024 * 1024


class BodyLimit:
    """Refuses a body that is too large, even when its announced length is missing or wrong."""

    def __init__(self, app: ASGIApp) -> None:
        self.app = app

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return
        path = scope["path"]
        if path.startswith("/v1/backup/"):
            limit = MAX_BACKUP_BYTES
        elif path == "/v1/coach/reply":
            limit = MAX_COACH_BYTES
        elif path == "/v1/coach/log":
            limit = MAX_COACH_LOG_BYTES
        elif path == "/v1/voice":
            limit = MAX_VOICE_BYTES
        elif path.startswith("/v1/raw/"):
            limit = MAX_RAW_BYTES
        else:
            limit = MAX_BODY_BYTES
        for header_name, header_value in scope.get("headers", ()):
            if header_name.lower() == b"content-length":
                try:
                    if int(header_value) > limit:
                        response = JSONResponse({"detail": "Envoi trop volumineux."}, status_code=413)
                        await response(scope, receive, send)
                        return
                except ValueError:
                    pass
                break
        chunks = bytearray()
        more = True
        while more:
            message = await receive()
            if message["type"] == "http.disconnect":
                return
            chunks.extend(message.get("body", b""))
            more = message.get("more_body", False)
            if len(chunks) > limit:
                response = JSONResponse({"detail": "Envoi trop volumineux."}, status_code=413)
                await response(scope, receive, send)
                return
        body = bytes(chunks)

        sent = False

        async def replay() -> Message:
            nonlocal sent
            if sent:
                return await receive()
            sent = True
            return {"type": "http.request", "body": body, "more_body": False}

        await self.app(scope, replay, send)


def create_app(
    settings: Settings | None = None,
    food_source: FoodSource | None = None,
    language_model: LanguageModel | None = None,
) -> FastAPI:
    settings = settings or get_settings()

    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        yield
        client = getattr(app.state.language_model, "_client", None)
        if client is not None and hasattr(client, "close"):
            client.close()
        app.state.store.close()
        app.state.raw.close()

    app = FastAPI(title="Noop", docs_url=None, redoc_url=None, openapi_url=None, lifespan=lifespan)
    app.state.settings = settings
    app.state.store = Store(settings.database_path)
    app.state.raw = RawArchive(settings.raw_dir)
    app.state.foods = food_source or open_food_source(settings.foods_path)
    app.state.language_model = language_model or open_language_model(settings)
    app.add_middleware(BodyLimit)

    @app.exception_handler(RequestValidationError)
    async def invalid_request(request: Request, error: RequestValidationError) -> JSONResponse:
        # Names the fields only: the default answer repeats what was sent, password included.
        fields = sorted({str(part) for item in error.errors() for part in item["loc"][1:2]})
        return JSONResponse({"detail": "Demande invalide.", "fields": fields}, status_code=422)

    @app.get("/health")
    def health() -> JSONResponse:
        with app.state.store.read() as db:
            db.execute("SELECT 1 FROM users LIMIT 1").fetchone()
        has_foods = Path(settings.foods_path).is_file()
        body = {"ok": has_foods, "foods": has_foods, "version": settings.version}
        return JSONResponse(body, status_code=200 if has_foods else 503)

    app.include_router(auth.router)
    # `meals` comes before `foods`: /v1/foods/recent must not be read as a food identifier.
    for module in (meals, goals, custom_foods, foods, backup, sentences, coach, voice, raw):
        app.include_router(module.router, dependencies=[Depends(current_user)])
    return app
