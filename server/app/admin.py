"""Account management, run on the server: python -m app.admin create-user --email someone@example.com"""

import argparse
import getpass
import sys
import uuid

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


def main(arguments: list[str] | None = None, store: Store | None = None) -> None:
    parser = argparse.ArgumentParser(prog="app.admin")
    parser.add_argument("command", choices=["create-user", "reset-password", "disable-user", "enable-user"])
    parser.add_argument("--email", required=True)
    options = parser.parse_args(arguments)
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


if __name__ == "__main__":
    main()
