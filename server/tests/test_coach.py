import json
import sqlite3

import httpx
import pytest
from fastapi.testclient import TestClient

from app.coach import MODELS
from app.config import Settings
from app.language_model import ModelUnavailable, OpenRouterModel
from app.main import create_app
from app.store import MIGRATIONS
from scripts import restore_check
from tests.conftest import FakeFoods, sign_in

HAIKU = "anthropic/claude-haiku-5.5"
SONNET = "anthropic/claude-sonnet-5.6"
IDS = [model for model, _, _ in MODELS]


class FakeModel:
    def __init__(self) -> None:
        self.text: str | Exception = "Bien dormi."
        self.received: list[tuple] = []

    def reply(self, model, instructions, messages):
        self.received.append((model, instructions, messages))
        if isinstance(self.text, Exception):
            raise self.text
        return self.text

    def transcribe(self, audio_base64, format, instructions):
        raise AssertionError("no voice here")


@pytest.fixture
def model() -> FakeModel:
    return FakeModel()


@pytest.fixture
def app(settings: Settings, model: FakeModel):
    return create_app(settings, FakeFoods(), model)


def message(content="Comment je vais ?", role="user"):
    return {"role": role, "content": content}


def ask(client: TestClient, instructions="Tu es un coach.", messages=None):
    body = {"instructions": instructions, "messages": [message()] if messages is None else messages}
    return client.post("/v1/coach/reply", json=body)


def test_an_account_is_required(anonymous):
    assert anonymous.get("/v1/coach").status_code == 401
    assert anonymous.put("/v1/coach", json={"model": SONNET}).status_code == 401
    assert ask(anonymous).status_code == 401


def test_default_then_saved_choice(client, model):
    state = client.get("/v1/coach").json()
    assert (state["available"], state["model"]) == (True, HAIKU)
    assert [entry["id"] for entry in state["models"]] == IDS
    assert state["models"][0] == {"id": HAIKU, "name": "Claude Haiku 5.5", "note": "Rapide et économique"}

    saved = client.put("/v1/coach", json={"model": SONNET})
    assert saved.status_code == 200 and saved.json() == state | {"model": SONNET}
    assert client.get("/v1/coach").json()["model"] == SONNET
    assert ask(client).json() == {"text": "Bien dormi.", "model": SONNET}
    assert model.received[0][0] == SONNET
    assert client.get("/v1/export").json()["coach_model"] == SONNET


def test_a_choice_no_longer_offered_gives_the_default(client, store):
    client.put("/v1/coach", json={"model": SONNET})
    with store.write() as db:
        db.execute("UPDATE coach_settings SET model = 'old/model'")
    assert client.get("/v1/coach").json()["model"] == HAIKU
    assert ask(client).json()["model"] == HAIKU


def test_a_default_outside_the_list_comes_first(settings, model):
    settings.coach_model = "other/model"
    app = create_app(settings, FakeFoods(), model)
    client = sign_in(app, app.state.store, "alice@example.com")
    state = client.get("/v1/coach").json()
    assert state["model"] == "other/model"
    assert state["models"][0] == {"id": "other/model", "name": "other/model", "note": ""}
    assert [entry["id"] for entry in state["models"][1:]] == IDS
    assert client.put("/v1/coach", json={"model": "other/model"}).status_code == 200


def test_unknown_model_is_refused(client):
    response = client.put("/v1/coach", json={"model": "other/model"})
    assert response.status_code == 422
    assert "liste" in response.json()["detail"]
    assert client.get("/v1/coach").json()["model"] == HAIKU


def test_each_account_has_its_own_choice(client, other_client):
    client.put("/v1/coach", json={"model": SONNET})
    assert other_client.get("/v1/coach").json()["model"] == HAIKU


def test_instructions_and_messages_are_passed_through(client, model):
    messages = [message("Salut"), message("Bonjour !", "assistant"), message("Et mon sommeil ?")]
    assert ask(client, "Réponds court.", messages).status_code == 200
    assert model.received == [(HAIKU, "Réponds court.", messages)]


@pytest.mark.parametrize(
    "values",
    [
        {"messages": []},
        {"messages": [message(), message("Oui", "assistant")]},
        {"messages": [message(role="system")]},
        {"messages": [message("")]},
        {"messages": [message("a" * 8001)]},
        {"messages": [message()] * 21},
        {"instructions": ""},
        {"instructions": "a" * 40001},
    ],
)
def test_bad_requests(client, model, values):
    assert ask(client, **values).status_code == 422
    assert model.received == []


def test_without_a_key(settings):
    app = create_app(settings, FakeFoods())
    client = sign_in(app, app.state.store, "alice@example.com")
    assert client.get("/v1/coach").json()["available"] is False
    response = ask(client)
    assert response.status_code == 503 and "coach" in response.json()["detail"]


def test_a_failing_model(client, model):
    model.text = ModelUnavailable("x")
    response = ask(client)
    assert response.status_code == 502 and "modèle" in response.json()["detail"]


def test_daily_limit(settings, model):
    settings.ai_requests_per_day = 1
    app = create_app(settings, FakeFoods(), model)
    client = sign_in(app, app.state.store, "alice@example.com")
    assert ask(client).status_code == 200
    assert ask(client).status_code == 429
    assert len(model.received) == 1


def test_a_long_conversation_is_accepted(client):
    messages = [message("a" * 8000)] * 8
    assert ask(client, "b" * 40000, messages).status_code == 200
    assert ask(client, "é" * 40000, [message("é" * 8000)] * 20).status_code == 200


def test_only_the_reply_has_the_larger_limit(client):
    assert client.put("/v1/coach", json={"model": "a" * 70000}).status_code == 413
    assert ask(client, "a" * 600_000).status_code == 413


def openrouter(settings: Settings, handler) -> OpenRouterModel:
    settings.openrouter_api_key = "test-key"
    return OpenRouterModel(settings, httpx.Client(transport=httpx.MockTransport(handler)))


def answered(content) -> httpx.Response:
    return httpx.Response(200, json={"choices": [{"message": {"content": content}}]})


def test_openrouter_request(settings):
    seen = {}

    def handler(request: httpx.Request) -> httpx.Response:
        seen.update(body=json.loads(request.content), auth=request.headers["authorization"])
        seen["read"] = request.extensions["timeout"]["read"]
        return answered(" Repos. ")

    assert openrouter(settings, handler).reply(SONNET, "a", [message("b")]) == "Repos."
    assert seen["body"] == {
        "model": SONNET,
        "messages": [{"role": "system", "content": "a"}, message("b")],
        "provider": {"zdr": True},
        "reasoning": {"effort": "low"},
        "max_tokens": 2000,
    }
    assert (seen["auth"], seen["read"]) == ("Bearer test-key", 60)


@pytest.mark.parametrize(
    "response",
    [httpx.Response(401, text="test-key"), httpx.Response(200, text="?"),
     httpx.Response(200, json={"choices": []}), answered(None), answered("  "), answered([])],
)
def test_openrouter_failures_show_neither_key_nor_content(settings, response):
    with pytest.raises(ModelUnavailable) as failure:
        openrouter(settings, lambda request: response).reply(SONNET, "secret", [message("secret")])
    assert "test-key" not in str(failure.value) and "secret" not in str(failure.value)
    assert failure.value.__cause__ is None


def test_empty_answer_is_a_502(settings):
    model = openrouter(settings, lambda request: answered(""))
    app = create_app(settings, FakeFoods(), model)
    client = sign_in(app, app.state.store, "alice@example.com")
    assert ask(client).status_code == 502


def test_a_backup_made_before_the_coach_can_still_be_checked(tmp_path):
    path = tmp_path / "old.db"
    db = sqlite3.connect(path)
    db.executescript("".join(MIGRATIONS[:3]))
    db.close()
    counts = restore_check.count_rows(path)
    assert counts["users"] == 0 and "coach_settings" not in counts
