from typing import Annotated

from fastapi import APIRouter, Depends

from app import accounts
from app.deps import SettingsDep, StoreDep, UserDep, client_ip
from app.schemas import Credentials, NewSession, Recovery, Registration, Session
from app.security import hash_token, normalize_email

router = APIRouter(prefix="/v1/auth", tags=["auth"])

AddressDep = Annotated[str, Depends(client_ip)]


@router.post("/login")
def login(body: Credentials, store: StoreDep, settings: SettingsDep, ip: AddressDep) -> Session:
    email = normalize_email(body.email)
    accounts.check_attempts(store, f"login:ip:{ip}", f"login:account:{hash_token(email)}")
    return accounts.log_in(store, settings, email, body.password, body.device)


@router.post("/register", status_code=201)
def register(body: Registration, store: StoreDep, settings: SettingsDep, ip: AddressDep) -> NewSession:
    accounts.check_attempts(store, f"register:ip:{ip}")
    return accounts.register(store, settings, body.invitation, body.email, body.password, body.device)


@router.post("/recover")
def recover(body: Recovery, store: StoreDep, settings: SettingsDep, ip: AddressDep) -> NewSession:
    email = normalize_email(body.email)
    accounts.check_attempts(store, f"login:ip:{ip}", f"login:account:{hash_token(email)}")
    return accounts.recover(store, settings, email, body.recovery_code, body.password, body.device)


@router.post("/logout", status_code=204)
def logout(user: UserDep, store: StoreDep) -> None:
    with store.write() as db:
        db.execute("DELETE FROM sessions WHERE token_hash = ?", (user.token_hash,))
