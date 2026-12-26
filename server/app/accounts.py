"""Accounts, their devices, and the invitations that open new ones."""

import sqlite3
import uuid
from datetime import UTC, datetime, timedelta

from fastapi import HTTPException

from app.config import Settings
from app.deps import User, allow
from app.schemas import Account, Device, Invitation, NewSession, Person, Session
from app.security import (
    DUMMY_PASSWORD_HASH,
    MIN_PASSWORD_LENGTH,
    hash_password,
    hash_token,
    new_code,
    new_token,
    normalize_code,
    normalize_email,
    verify_password,
)
from app.store import Store, to_utc_text, utc_now

INVITATION_LIFE = timedelta(days=7)
MAX_INVITATIONS = 20
INVITATION_GROUPS = 2
RECOVERY_GROUPS = 4
ATTEMPT_LIMIT = 15
ATTEMPT_WINDOW_SECONDS = 300


def check_attempts(store: Store, *buckets: str) -> None:
    for bucket in buckets:
        if not allow(store, bucket, ATTEMPT_LIMIT, ATTEMPT_WINDOW_SECONDS):
            raise HTTPException(429, "Trop d'essais. Attends quelques minutes.")


def check_new_password(password: str) -> None:
    if len(password) < MIN_PASSWORD_LENGTH:
        raise HTTPException(422, f"Le mot de passe doit avoir au moins {MIN_PASSWORD_LENGTH} caractères.")


def new_recovery_code() -> tuple[str, str]:
    """The code, and the fingerprint to keep. Long and random: a slow hash would add nothing."""
    code = new_code(RECOVERY_GROUPS)
    return code, hash_token(code)


def open_session(db: sqlite3.Connection, settings: Settings, user_id: str, email: str, device: str | None) -> Session:
    token = new_token()
    now = utc_now()
    expires_at = to_utc_text(datetime.now(UTC) + timedelta(days=settings.session_ttl_days))
    db.execute("DELETE FROM sessions WHERE expires_at <= ?", (now,))
    db.execute(
        """INSERT INTO sessions (token_hash, user_id, created_at, expires_at, id, device, last_seen_at)
           VALUES (?, ?, ?, ?, ?, ?, ?)""",
        (hash_token(token), user_id, now, expires_at, uuid.uuid4().hex, (device or "").strip() or None, now),
    )
    return Session(token=token, expires_at=expires_at, email=email)


def log_in(store: Store, settings: Settings, email: str, password: str, device: str | None) -> Session:
    with store.read() as db:
        row = db.execute("SELECT id, password_hash, disabled FROM users WHERE email = ?", (email,)).fetchone()
    valid = verify_password(password, row["password_hash"] if row else DUMMY_PASSWORD_HASH)
    if row is None or not valid or row["disabled"]:
        raise HTTPException(401, "E-mail ou mot de passe incorrect.")
    with store.write() as db:
        return open_session(db, settings, row["id"], email, device)


def register(
    store: Store, settings: Settings, invitation: str, email: str, password: str, device: str | None
) -> NewSession:
    email = normalize_email(email)
    code = normalize_code(invitation)
    with store.read() as db:
        valid = db.execute(
            "SELECT 1 FROM invitations WHERE code = ? AND expires_at > ?", (code, utc_now())
        ).fetchone()
    # Before anything else: without an invitation, nobody learns which accounts exist.
    if valid is None:
        raise HTTPException(403, "Ce code d'invitation n'est pas valable ou a expiré.")
    name, _, domain = email.partition("@")
    if not name or not domain or any(char.isspace() for char in email):
        raise HTTPException(422, "Cet e-mail n'est pas valide.")
    check_new_password(password)
    password_hash = hash_password(password)
    recovery_code, recovery_hash = new_recovery_code()
    user_id = str(uuid.uuid4())
    with store.write() as db:
        if db.execute("SELECT 1 FROM users WHERE email = ?", (email,)).fetchone():
            raise HTTPException(409, "Un compte existe déjà avec cet e-mail.")
        # Used up in the same transaction: two requests cannot share one code.
        used = db.execute("DELETE FROM invitations WHERE code = ? AND expires_at > ?", (code, utc_now()))
        if used.rowcount != 1:
            raise HTTPException(403, "Ce code d'invitation n'est pas valable ou a expiré.")
        db.execute(
            "INSERT INTO users (id, email, password_hash, created_at, recovery_hash) VALUES (?, ?, ?, ?, ?)",
            (user_id, email, password_hash, utc_now(), recovery_hash),
        )
        session = open_session(db, settings, user_id, email, device)
    return NewSession(**session.model_dump(), recovery_code=recovery_code)


def recover(
    store: Store, settings: Settings, email: str, recovery_code: str, password: str, device: str | None
) -> NewSession:
    """A new password against the recovery code, which is replaced. Every device is signed out."""
    check_new_password(password)
    password_hash = hash_password(password)
    typed_hash = hash_token(normalize_code(recovery_code))
    new_recovery, new_hash = new_recovery_code()
    with store.write() as db:
        row = db.execute(
            "SELECT id FROM users WHERE email = ? AND recovery_hash = ? AND disabled = 0", (email, typed_hash)
        ).fetchone()
        if row is None:
            raise HTTPException(401, "E-mail ou code de secours incorrect.")
        db.execute(
            "UPDATE users SET password_hash = ?, recovery_hash = ? WHERE id = ?",
            (password_hash, new_hash, row["id"]),
        )
        db.execute("DELETE FROM sessions WHERE user_id = ?", (row["id"],))
        session = open_session(db, settings, row["id"], email, device)
    return NewSession(**session.model_dump(), recovery_code=new_recovery)


def describe(store: Store, user: User) -> Account:
    with store.read() as db:
        row = db.execute("SELECT created_at, recovery_hash FROM users WHERE id = ?", (user.id,)).fetchone()
        sessions = db.execute(
            """SELECT id, device, created_at, last_seen_at, token_hash FROM sessions
               WHERE user_id = ? AND expires_at > ? ORDER BY last_seen_at DESC""",
            (user.id, utc_now()),
        ).fetchall()
    devices = [
        Device(
            id=session["id"],
            name=session["device"],
            created_at=session["created_at"],
            last_seen_at=session["last_seen_at"],
            current=session["token_hash"] == user.token_hash,
        )
        for session in sessions
    ]
    devices.sort(key=lambda device: not device.current)
    return Account(
        email=user.email,
        created_at=row["created_at"],
        owner=user.owner,
        has_recovery_code=row["recovery_hash"] is not None,
        devices=devices,
    )


def confirm_password(store: Store, user: User, password: str) -> None:
    """Asked again before what cannot be undone: an unlocked phone is not enough."""
    check_attempts(store, f"password:{user.id}")
    with store.read() as db:
        row = db.execute("SELECT password_hash FROM users WHERE id = ?", (user.id,)).fetchone()
    if row is None or not verify_password(password, row["password_hash"]):
        # Not 401, which means that the session is over.
        raise HTTPException(403, "Mot de passe incorrect.")


def change_password(store: Store, user: User, current: str, password: str) -> None:
    confirm_password(store, user, current)
    check_new_password(password)
    password_hash = hash_password(password)
    with store.write() as db:
        db.execute("UPDATE users SET password_hash = ? WHERE id = ?", (password_hash, user.id))
        db.execute("DELETE FROM sessions WHERE user_id = ? AND token_hash != ?", (user.id, user.token_hash))


def replace_recovery_code(store: Store, user_id: str) -> str:
    code, code_hash = new_recovery_code()
    with store.write() as db:
        changed = db.execute("UPDATE users SET recovery_hash = ? WHERE id = ?", (code_hash, user_id))
        if changed.rowcount != 1:
            raise HTTPException(404, "Compte introuvable.")
    return code


def sign_out_device(store: Store, user: User, device_id: str) -> None:
    with store.write() as db:
        if not db.execute("DELETE FROM sessions WHERE id = ? AND user_id = ?", (device_id, user.id)).rowcount:
            raise HTTPException(404, "Appareil introuvable.")


def delete_account(store: Store, user: User, password: str) -> None:
    """The account's rows go with it: every table refers to `users` with ON DELETE CASCADE."""
    confirm_password(store, user, password)
    with store.write() as db:
        if user.owner and db.execute("SELECT 1 FROM users WHERE id != ?", (user.id,)).fetchone():
            raise HTTPException(409, "D'autres personnes utilisent ce serveur : leur accès dépend de ton compte.")
        db.execute("DELETE FROM users WHERE id = ?", (user.id,))
        buckets = [f"{kind}:{user.id}" for kind in ("ai", "coach", "password")]
        buckets.append(f"login:account:{hash_token(user.email)}")
        db.executemany("DELETE FROM rate_limits WHERE bucket = ?", [(bucket,) for bucket in buckets])


def list_invitations(store: Store) -> list[Invitation]:
    with store.read() as db:
        rows = db.execute(
            "SELECT code, created_at, expires_at FROM invitations WHERE expires_at > ? ORDER BY created_at DESC",
            (utc_now(),),
        ).fetchall()
    return [Invitation(**dict(row)) for row in rows]


def invite(store: Store, user: User) -> Invitation:
    invitation = Invitation(
        code=new_code(INVITATION_GROUPS),
        created_at=utc_now(),
        expires_at=to_utc_text(datetime.now(UTC) + INVITATION_LIFE),
    )
    with store.write() as db:
        db.execute("DELETE FROM invitations WHERE expires_at <= ?", (utc_now(),))
        if db.execute("SELECT COUNT(*) FROM invitations").fetchone()[0] >= MAX_INVITATIONS:
            raise HTTPException(409, "Trop d'invitations en cours. Annules-en une d'abord.")
        db.execute(
            "INSERT INTO invitations (code, created_by, created_at, expires_at) VALUES (?, ?, ?, ?)",
            (invitation.code, user.id, invitation.created_at, invitation.expires_at),
        )
    return invitation


def cancel_invitation(store: Store, code: str) -> None:
    with store.write() as db:
        if not db.execute("DELETE FROM invitations WHERE code = ?", (normalize_code(code),)).rowcount:
            raise HTTPException(404, "Invitation introuvable.")


def list_people(store: Store, user: User) -> list[Person]:
    with store.read() as db:
        rows = db.execute(
            "SELECT id, email, created_at, disabled FROM users WHERE id != ? ORDER BY created_at", (user.id,)
        ).fetchall()
    return [Person(**dict(row)) for row in rows]


def set_access(store: Store, user: User, person_id: str, disabled: bool) -> None:
    if person_id == user.id:
        raise HTTPException(409, "Tu ne peux pas couper ton propre accès.")
    with store.write() as db:
        if not db.execute("UPDATE users SET disabled = ? WHERE id = ?", (disabled, person_id)).rowcount:
            raise HTTPException(404, "Compte introuvable.")
        if disabled:
            db.execute("DELETE FROM sessions WHERE user_id = ?", (person_id,))
