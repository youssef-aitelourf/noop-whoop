"""The coach: the server holds the key and the model choice, the iPhone holds neither.

The app writes the instructions and the conversation. Answering saves nothing of them:
the history is what the app sends to `coach_log`.
"""

from typing import Annotated, Literal

from pydantic import BaseModel, Field, field_validator

from app.schemas import Input
from app.store import Store

# (id, name, note), in the order the app shows them.
MODELS = (
    ("anthropic/claude-haiku-5.5", "Claude Haiku 5.5", "Rapide et économique"),
    ("anthropic/claude-sonnet-5.6", "Claude Sonnet 5.6", "Plus fin, plus cher"),
    ("google/gemini-4-hydrogen", "Gemini 4 Hydrogen", "Équilibré"),
    ("deepseek/deepseek-v4.1-flash-1214", "DeepSeek V4.1 Flash", "Le moins cher"),
)


class CoachModel(BaseModel):
    id: str
    name: str
    note: str


class CoachState(BaseModel):
    available: bool
    model: str
    models: list[CoachModel]


class ModelChoice(Input):
    model: Annotated[str, Field(min_length=1, max_length=120)]


class Message(Input):
    role: Literal["user", "assistant"]
    content: Annotated[str, Field(min_length=1, max_length=8000)]


class ReplyIn(Input):
    instructions: Annotated[str, Field(min_length=1, max_length=40000)]
    messages: Annotated[list[Message], Field(min_length=1, max_length=20)]

    @field_validator("messages")
    @classmethod
    def ends_with_the_user(cls, messages: list[Message]) -> list[Message]:
        if messages[-1].role != "user":
            raise ValueError("the last message must come from the user")
        return messages


class Reply(BaseModel):
    text: str
    model: str


def offered(default: str) -> list[CoachModel]:
    """The list, with the server's default first when it is not one of them."""
    models = [CoachModel(id=model, name=name, note=note) for model, name, note in MODELS]
    if all(model.id != default for model in models):
        models.insert(0, CoachModel(id=default, name=default, note=""))
    return models


def model_in_use(store: Store, user_id: str, default: str) -> str:
    """The saved choice while it is still offered, else the default."""
    saved = saved_model(store, user_id)
    return saved if saved and any(model.id == saved for model in offered(default)) else default


def saved_model(store: Store, user_id: str) -> str | None:
    with store.read() as db:
        row = db.execute("SELECT model FROM coach_settings WHERE user_id = ?", (user_id,)).fetchone()
    return row["model"] if row else None


def save_model(store: Store, user_id: str, model: str) -> None:
    with store.write() as db:
        db.execute(
            """INSERT INTO coach_settings (user_id, model) VALUES (?, ?)
               ON CONFLICT (user_id) DO UPDATE SET model = excluded.model""",
            (user_id, model),
        )
