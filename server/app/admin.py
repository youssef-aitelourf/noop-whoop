"""Account management, run on the server: python -m app.admin create-user --email someone@example.com

`coach-log` prints the latest lines of an account's coach history.
"""

import argparse
import getpass
import json
import sys
import uuid
from typing import Any

from app import coach_log
from app.config import get_settings
from app.security import MIN_PASSWORD_LENGTH, hash_password, normalize_email
from app.store import Store, utc_now


def read_password() -> str:
    if not sys.stdin.isatty():
        password = sys.stdin.readline().rstrip("\n")
    else:
        password = getpass.getpass("Mot de passe (rien ne s'affiche) : ")
        if getpass.getpass("Encore une fois : ") != password:
            sys.exit("Les deux mots de passe sont différents. Rien n'a changé.")
    if len(password) < MIN_PASSWORD_LENGTH:
        sys.exit(f"Il faut au moins {MIN_PASSWORD_LENGTH} caractères. Rien n'a changé.")
    return password


def create_user(store: Store, email: str, password: str) -> None:
    with store.write() as db:
        if db.execute("SELECT 1 FROM users WHERE email = ?", (email,)).fetchone():
            sys.exit("Ce compte existe déjà. Utilise reset-password.")
        db.execute(
            "INSERT INTO users (id, email, password_hash, created_at) VALUES (?, ?, ?, ?)",
            (str(uuid.uuid4()), email, hash_password(password), utc_now()),
        )


def update_user(store: Store, email: str, assignment: str, values: tuple[object, ...]) -> None:
    """Applies a change and closes every open session of the account."""
    with store.write() as db:
        row = db.execute("SELECT id FROM users WHERE email = ?", (email,)).fetchone()
        if row is None:
            sys.exit("Aucun compte avec cet e-mail.")
        db.execute(f"UPDATE users SET {assignment} WHERE id = ?", (*values, row["id"]))
        db.execute("DELETE FROM sessions WHERE user_id = ?", (row["id"],))


def make_owner(store: Store, email: str) -> None:
    """The one account that invites people: the previous one loses the role."""
    with store.write() as db:
        if db.execute("SELECT 1 FROM users WHERE email = ?", (email,)).fetchone() is None:
            sys.exit("Aucun compte avec cet e-mail.")
        db.execute("UPDATE users SET owner = (email = ?)", (email,))


def _printable(text: str) -> str:
    """Stored text must not drive the terminal."""
    return "".join(char if char.isprintable() or char in "\n\t" else "\ufffd" for char in text)


def _json(value: Any) -> str:
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"))


def describe_line(event: dict[str, Any]) -> str:
    payload = event["payload"]
    # 2026-03-01T10:00:00.000000Z
    when = f"{event['at'][:10]} {event['at'][11:19]} UTC"
    match event["kind"], payload:
        case "message", {"message": {"role": str(role), "content": str(content)}}:
            text = f"{role} : {content}"
        case "decision", {"outcome": str(outcome), "action": dict(action)}:
            text = f"{outcome} : {_json(action)}"
            if detail := payload.get("detail"):
                text += f" ({detail})"
        case _:
            text = f"{event['kind']} : {_json(payload)}"
    return _printable(f"{when}  {text}").replace("\n", "\n    ")


def print_coach_log(store: Store, email: str, limit: int) -> None:
    with store.read() as db:
        row = db.execute("SELECT id FROM users WHERE email = ?", (email,)).fetchone()
    if row is None:
        sys.exit("Aucun compte avec cet e-mail.")
    events = coach_log.page(store, row["id"], limit=limit)["events"]
    if not events:
        print("Historique vide.")
    for event in reversed(events):
        print(describe_line(event))


def main(arguments: list[str] | None = None, store: Store | None = None) -> None:
    parser = argparse.ArgumentParser(prog="app.admin")
    parser.add_argument(
        "command", choices=["create-user", "reset-password", "disable-user", "enable-user", "make-owner", "coach-log"]
    )
    parser.add_argument("--email", required=True)
    parser.add_argument("--limit", type=int, default=50, help="coach-log : nombre de lignes")
    options = parser.parse_args(arguments)
    if options.limit < 1:
        sys.exit("--limit doit être au moins 1.")
    email = normalize_email(options.email)
    if "@" not in email:
        sys.exit("Cet e-mail n'est pas valide.")
    store = store or Store(get_settings().database_path)

    match options.command:
        case "create-user":
            create_user(store, email, read_password())
            print("Compte créé.")
        case "reset-password":
            update_user(store, email, "password_hash = ?", (hash_password(read_password()),))
            print("Mot de passe changé. Les appareils connectés doivent se reconnecter.")
        case "disable-user":
            update_user(store, email, "disabled = 1", ())
            print("Compte désactivé.")
        case "enable-user":
            update_user(store, email, "disabled = 0", ())
            print("Compte réactivé.")
        case "make-owner":
            make_owner(store, email)
            print("Ce compte peut maintenant inviter des personnes et gérer leur accès.")
        case "coach-log":
            print_coach_log(store, email, options.limit)


if __name__ == "__main__":
    main()
