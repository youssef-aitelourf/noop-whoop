import ipaddress
import time
from dataclasses import dataclass
from typing import Annotated

from fastapi import Depends, HTTPException, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from app.config import Settings
from app.custom_foods import AccountFoods
from app.security import hash_token
from app.store import Store, utc_now


@dataclass(frozen=True)
class User:
    id: str
    email: str
    token_hash: str


def get_store(request: Request) -> Store:
    return request.app.state.store


def get_app_settings(request: Request) -> Settings:
    return request.app.state.settings


StoreDep = Annotated[Store, Depends(get_store)]
SettingsDep = Annotated[Settings, Depends(get_app_settings)]


def current_user(
    store: StoreDep,
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(HTTPBearer(auto_error=False))],
) -> User:
    if credentials is None:
        raise HTTPException(401, "Connexion requise.")
    token_hash = hash_token(credentials.credentials)
    with store.read() as db:
        row = db.execute(
            """SELECT users.id, users.email FROM sessions JOIN users ON users.id = sessions.user_id
               WHERE sessions.token_hash = ? AND sessions.expires_at > ? AND users.disabled = 0""",
            (token_hash, utc_now()),
        ).fetchone()
    if row is None:
        raise HTTPException(401, "Session expirée. Reconnecte-toi.")
    return User(id=row["id"], email=row["email"], token_hash=token_hash)


UserDep = Annotated[User, Depends(current_user)]


def get_foods(request: Request, user: UserDep, store: StoreDep) -> AccountFoods:
    return AccountFoods(store, request.app.state.foods, user.id)


FoodsDep = Annotated[AccountFoods, Depends(get_foods)]


def client_ip(request: Request, settings: SettingsDep) -> str:
    """The caller's address. `X-Real-IP` counts only when the shared Caddy sent it."""
    peer = request.client.host if request.client else ""
    try:
        address = ipaddress.ip_address(peer)
    except ValueError:
        return "unknown"
    if any(address in network for network in settings.trusted_networks()):
        forwarded = request.headers.get("x-real-ip", "").strip()
        if forwarded:
            try:
                return str(ipaddress.ip_address(forwarded))
            except ValueError:
                pass
    return peer


def allow(store: Store, bucket: str, limit: int, seconds: int) -> bool:
    """Counts one attempt and says whether it stays within `limit` over the last `seconds`."""
    now = time.time()
    with store.write() as db:
        db.execute("DELETE FROM rate_limits WHERE bucket = ? AND at <= ?", (bucket, now - seconds))
        # Prune expired rows from abandoned buckets (e.g. one-off login IPs) older than 24h.
        db.execute("DELETE FROM rate_limits WHERE at <= ?", (now - max(seconds, 86400),))
        count = db.execute("SELECT COUNT(*) FROM rate_limits WHERE bucket = ?", (bucket,)).fetchone()[0]
        if count >= limit:
            return False
        db.execute("INSERT INTO rate_limits (bucket, at) VALUES (?, ?)", (bucket, now))
    return True
