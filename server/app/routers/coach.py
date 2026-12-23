from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, HTTPException, Query, Request
from fastapi.responses import JSONResponse

from app import coach, coach_log
from app.backup import PlausibleDate
from app.deps import SettingsDep, StoreDep, UserDep, allow
from app.language_model import ModelUnavailable

router = APIRouter(prefix="/v1", tags=["coach"])

DAY_SECONDS = 24 * 3600


def _state(request: Request, user: UserDep, store: StoreDep, settings: SettingsDep) -> coach.CoachState:
    return coach.CoachState(
        available=request.app.state.language_model is not None,
        model=coach.model_in_use(store, user.id, settings.coach_model),
        models=coach.offered(settings.coach_model),
    )


@router.get("/coach")
def get_coach(request: Request, user: UserDep, store: StoreDep, settings: SettingsDep) -> coach.CoachState:
    return _state(request, user, store, settings)


@router.put("/coach")
def set_coach(
    body: coach.ModelChoice, request: Request, user: UserDep, store: StoreDep, settings: SettingsDep
) -> coach.CoachState:
    if all(model.id != body.model for model in coach.offered(settings.coach_model)):
        raise HTTPException(422, "Ce modèle n'est pas proposé par ton serveur. Choisis-en un dans la liste.")
    coach.save_model(store, user.id, body.model)
    return _state(request, user, store, settings)


@router.post("/coach/reply")
def reply(
    body: coach.ReplyIn, request: Request, user: UserDep, store: StoreDep, settings: SettingsDep
) -> coach.Reply:
    language_model = request.app.state.language_model
    if language_model is None:
        raise HTTPException(503, "Le coach n'est pas activé sur ton serveur.")
    if not allow(store, f"coach:{user.id}", settings.ai_requests_per_day, DAY_SECONDS):
        raise HTTPException(429, "Limite de messages au coach atteinte pour aujourd'hui. Reviens demain.")
    model = coach.model_in_use(store, user.id, settings.coach_model)
    messages = [message.model_dump() for message in body.messages]
    try:
        text = language_model.reply(model, body.instructions, messages)
    except ModelUnavailable:
        raise HTTPException(502, "Le modèle ne répond pas. Réessaie, ou choisis un autre modèle.") from None
    return coach.Reply(text=text, model=model)


@router.post("/coach/log", status_code=204)
def append_log(body: coach_log.EventsIn, user: UserDep, store: StoreDep) -> None:
    coach_log.append(store, user.id, body.events)


# `JSONResponse` sends the stored lines as is, like the copies of the iPhone's data.
@router.get("/coach/log")
def get_log(
    user: UserDep,
    store: StoreDep,
    before: PlausibleDate | None = None,
    before_id: UUID | None = None,
    limit: Annotated[int, Query(ge=1, le=200)] = 100,
) -> JSONResponse:
    if (before is None) != (before_id is None):
        raise HTTPException(422, "Il faut donner `before` et `before_id` ensemble.")
    return JSONResponse(coach_log.page(store, user.id, before, before_id, limit))


@router.delete("/coach/log", status_code=204)
def delete_log(user: UserDep, store: StoreDep) -> None:
    coach_log.delete(store, user.id)
