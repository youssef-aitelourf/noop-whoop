import hashlib
import hmac
import secrets

PBKDF2_ITERATIONS = 600_000
MIN_PASSWORD_LENGTH = 12
# Checked when the account does not exist, so that both answers take the same time.
DUMMY_PASSWORD_HASH = f"pbkdf2_sha256${PBKDF2_ITERATIONS}${'00' * 16}${'00' * 32}"


def normalize_email(email: str) -> str:
    return email.strip().lower()


def hash_password(password: str) -> str:
    salt = secrets.token_bytes(16)
    digest = hashlib.pbkdf2_hmac("sha256", password.encode(), salt, PBKDF2_ITERATIONS)
    return f"pbkdf2_sha256${PBKDF2_ITERATIONS}${salt.hex()}${digest.hex()}"


def verify_password(password: str, stored: str) -> bool:
    try:
        algorithm, iterations, salt, expected = stored.split("$")
        if algorithm != "pbkdf2_sha256":
            return False
        actual = hashlib.pbkdf2_hmac("sha256", password.encode(), bytes.fromhex(salt), int(iterations))
        return hmac.compare_digest(actual, bytes.fromhex(expected))
    except ValueError:
        return False


def new_token() -> str:
    return secrets.token_urlsafe(36)


def hash_token(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


# Without the characters that are mistaken for one another when copied by hand.
CODE_ALPHABET = "23456789ABCDEFGHJKMNPQRSTVWXYZ"


def new_code(groups: int) -> str:
    """Groups of four characters: two for an invitation, four for a recovery code."""
    return "-".join("".join(secrets.choice(CODE_ALPHABET) for _ in range(4)) for _ in range(groups))


def normalize_code(typed: str) -> str:
    """What was typed, written as `new_code` writes it: the case, spaces and dashes do not matter."""
    letters = "".join(char for char in typed.upper() if char.isascii() and char.isalnum())
    return "-".join(letters[start : start + 4] for start in range(0, len(letters), 4))
