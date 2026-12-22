from datetime import UTC, datetime, timedelta
from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException

from app.deps import SettingsDep, StoreDep, UserDep, allow, client_ip
from app.schemas import Credentials, Session
from app.security import DUMMY_PASSWORD_HASH, hash_token, new_token, normalize_email, verify_password
from app.store import to_utc_text, utc_now

router = APIRouter(prefix="/v1/auth", tags=["auth"])

LOGIN_LIMIT = 15
LOGIN_WINDOW_SECONDS = 300


@router.post("/login")
def login(
    body: Credentials,
    store: StoreDep,
    settings: SettingsDep,
    ip: Annotated[str, Depends(client_ip)],
) -> Session:
    email = normalize_email(body.email)
    for bucket in (f"login:ip:{ip}", f"login:account:{hash_token(email)}"):
        if not allow(store, bucket, LOGIN_LIMIT, LOGIN_WINDOW_SECONDS):
            raise HTTPException(429, "Trop d'essais. Attends quelques minutes.")

    with store.read() as db:
        row = db.execute("SELECT id, password_hash, disabled FROM users WHERE email = ?", (email,)).fetchone()
    valid = verify_password(body.password, row["password_hash"] if row else DUMMY_PASSWORD_HASH)
    if row is None or not valid or row["disabled"]:
        raise HTTPException(401, "E-mail ou mot de passe incorrect.")

    token = new_token()
    expires_at = to_utc_text(datetime.now(UTC) + timedelta(days=settings.session_ttl_days))
    with store.write() as db:
        db.execute("DELETE FROM sessions WHERE expires_at <= ?", (utc_now(),))
        db.execute(
            "INSERT INTO sessions (token_hash, user_id, created_at, expires_at) VALUES (?, ?, ?, ?)",
            (hash_token(token), row["id"], utc_now(), expires_at),
        )
    return Session(token=token, expires_at=expires_at, email=email)


@router.post("/logout", status_code=204)
def logout(user: UserDep, store: StoreDep) -> None:
    with store.write() as db:
        db.execute("DELETE FROM sessions WHERE token_hash = ?", (user.token_hash,))
