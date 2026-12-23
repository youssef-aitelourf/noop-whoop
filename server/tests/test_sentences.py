import json

import httpx
import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.language_model import ModelUnavailable, OpenRouterModel
from app.main import create_app
from app.schemas import Food
from tests.conftest import BREAD, CREAM_CHEESE, FakeFoods, sign_in

OIL = Food(id="ciqual:3", source="ciqual", name="Huile d'olive", unit="ml", grams_per_ml=0.92, kcal=828, fat=92)
LIGHT = Food(id="off:4", source="off", name="Fromage à tartiner light", brand="Exemple", kcal=150, protein=7, fat=11)


class FakeModel:
    """Gives prepared answers and remembers what it received."""

    def __init__(self) -> None:
        self.answers: list = []
        self.received: list[dict] = []

    def answer(self, instructions, content, schema):
        self.received.append(json.loads(content))
        answer = self.answers.pop(0)
        if isinstance(answer, Exception):
            raise answer
        return answer

    def transcribe(self, audio_base64, format, instructions):
        raise AssertionError("no voice here")


def read(name, **values):
    item = {
        "keep": None, "name": name, "brand": None, "amount": None, "unit": "piece",
        "piece_name": None, "grams_each": 100, "meal": None,
    }
    return item | values


def choices(*candidates):
    return {"choices": [{"item": item, "candidate": candidate} for item, candidate in enumerate(candidates)]}


@pytest.fixture
def model() -> FakeModel:
    return FakeModel()


@pytest.fixture
def app(settings: Settings, model: FakeModel):
    return create_app(settings, FakeFoods(CREAM_CHEESE, BREAD, OIL, LIGHT), model)


def parse(client: TestClient, text="phrase", **values):
    return client.post("/v1/parse", json={"text": text, "local_time": "12:30"} | values)


def test_weight_said_in_the_sentence(client, model):
    model.answers = [
        {"items": [read("fromage à tartiner nature", brand="Exemple", amount=30, unit="g", grams_each=1)]},
        choices(0),
    ]
    item = parse(client).json()["items"][0]
    assert item["food"]["id"] == "off:1"
    assert (item["quantity"], item["portion_label"], item["grams"], item["estimated"]) == (30, "g", 30, False)


def test_portion_weight_comes_from_the_database(client, model):
    model.answers = [
        {"items": [read("pain complet", amount=2, piece_name="tranches", grams_each=999)]}, choices(0)
    ]
    item = parse(client).json()["items"][0]
    assert (item["quantity"], item["portion_label"], item["grams"], item["estimated"]) == (2, "tranche", 70, False)


def test_guessed_weight_is_marked(client, model):
    model.answers = [
        {"items": [read("pain complet", amount=2, piece_name="petit bout", grams_each=20), read("pain complet")]},
        choices(0, 0),
    ]
    first, second = parse(client).json()["items"]
    assert (first["portion_label"], first["grams"], first["estimated"]) == ("petit bout", 40, True)
    # Nothing said about the amount: one portion, still a guess.
    assert (second["quantity"], second["grams"], second["estimated"]) == (1, 35, True)


def test_oil_by_volume(client, model):
    model.answers = [{"items": [read("huile d'olive", amount=1, unit="cl", grams_each=1)]}, choices(0)]
    item = parse(client).json()["items"][0]
    assert (item["quantity"], item["portion_label"], item["grams"]) == (10, "ml", 9.2)


def test_unknown_food_does_not_stop_the_others(client, model):
    model.answers = [
        {"items": [read("licorne"), read("pain complet", amount=1)]},
        {"choices": [{"item": 1, "candidate": 0}, {"item": 0, "candidate": 0}]},
    ]
    first, second = parse(client).json()["items"]
    assert first["food"] is None and first["query"] == "licorne"
    assert second["food"]["id"] == "ciqual:2"


@pytest.mark.parametrize("candidate", [7, -1, None, "off:1"])
def test_only_an_offered_food_can_be_chosen(client, model, candidate):
    model.answers = [{"items": [read("fromage")]}, choices(candidate)]
    item = parse(client).json()["items"][0]
    assert item["food"] is None
    assert {food["id"] for food in item["alternatives"]} == {"off:1", "off:4"}


def test_no_food_in_the_sentence(client, model):
    model.answers = [{"items": []}]
    assert parse(client).json() == {"items": []}
    assert len(model.received) == 1


def test_correction_keeps_the_rest(client, model):
    current = [
        {"query": "pain complet", "food_id": "ciqual:2", "quantity": 2, "portion_label": "tranche",
         "grams": 70, "estimated": False, "meal": "lunch"},
        {"query": "fromage à tartiner", "food_id": "off:1", "quantity": 30, "portion_label": "g", "grams": 30},
    ]
    model.answers = [
        {"items": [read("ignoré", keep=0), read("fromage à tartiner light", amount=30, unit="g")]}, choices(None, 0)
    ]
    model.answers[1] = {"choices": [{"item": 1, "candidate": 0}]}
    first, second = parse(client, "non, le light", current=current).json()["items"]
    assert (first["food"]["id"], first["grams"], first["meal"]) == ("ciqual:2", 70, "lunch")
    assert (second["food"]["id"], second["grams"]) == ("off:4", 30)
    assert model.received[0]["liste_actuelle"][1]["aliment"] == "Fromage à tartiner nature Exemple"


def test_a_replaced_food_does_not_give_its_name_to_the_new_one(client, model):
    current = [
        {"query": "pain", "food_id": "ciqual:2", "quantity": 1, "portion_label": "pain", "grams": 100}
    ]
    model.answers = [
        {"items": [read("fromage à tartiner", amount=1, piece_name="pain", grams_each=40)]}, choices(0)
    ]
    item = parse(client, "non, du fromage", current=current).json()["items"][0]
    assert (item["quantity"], item["portion_label"], item["grams"]) == (100, "g", 100)


@pytest.mark.parametrize(
    "answer",
    [ModelUnavailable("x"), {}, {"items": [{"name": "pain"}]}, {"items": None},
     {"items": [read("pain", amount=-3)]}, {"items": [read("pain", grams_each=1e9)]}],
)
def test_unusable_answer(client, model, answer):
    model.answers = [answer]
    response = parse(client)
    assert response.status_code == 502
    assert "Cherche" in response.json()["detail"] or "cherche" in response.json()["detail"]


def test_nothing_is_saved(client, model):
    model.answers = [{"items": [read("pain complet", amount=1)]}, choices(0)]
    parse(client)
    assert client.get("/v1/foods/recent").json() == []


def test_bad_requests(client):
    assert parse(client, "").status_code == 422
    assert parse(client, "a" * 501).status_code == 422
    assert client.post("/v1/parse", json={"text": "pain", "local_time": "25:00"}).status_code == 422


def test_daily_limit(settings, model):
    settings.ai_requests_per_day = 1
    app = create_app(settings, FakeFoods(), model)
    client = sign_in(app, app.state.store, "alice@example.com")
    model.answers = [{"items": []}, {"items": []}]
    assert parse(client).status_code == 200
    assert parse(client).status_code == 429


def test_without_a_key(settings):
    app = create_app(settings, FakeFoods())
    client = sign_in(app, app.state.store, "alice@example.com")
    assert parse(client).status_code == 503


def openrouter(settings: Settings, handler) -> OpenRouterModel:
    settings.openrouter_api_key = "test-key"
    return OpenRouterModel(settings, httpx.Client(transport=httpx.MockTransport(handler)))


def test_openrouter_request(settings):
    seen = {}

    def handler(request: httpx.Request) -> httpx.Response:
        seen.update(json.loads(request.content), auth=request.headers["authorization"])
        return httpx.Response(200, json={"choices": [{"message": {"content": '{"items": []}'}}]})

    assert openrouter(settings, handler).answer("a", "b", {"type": "object"}) == {"items": []}
    assert seen["provider"] == {"zdr": True, "require_parameters": True}
    assert seen["model"] == settings.ai_model
    assert seen["auth"] == "Bearer test-key"


@pytest.mark.parametrize(
    "response",
    [httpx.Response(500), httpx.Response(200, text="?"), httpx.Response(200, json={"choices": []}),
     httpx.Response(200, json={"choices": [{"message": {"content": None}}]}),
     httpx.Response(200, json={"choices": [{"message": {"content": "[]"}}]})],
)
def test_openrouter_failures(settings, response):
    with pytest.raises(ModelUnavailable):
        openrouter(settings, lambda request: response).answer("a", "b", {})


def test_brand_candidates_prioritize_matching_brand(settings, model, tmp_path):
    from app.foods import SQLiteFoodSource
    from scripts import build_foods

    wrong_brand = Food(id="off:10", source="off", name="Crunchy Oats Chocolate", brand="Other", kcal=470, protein=8, net_carbs=60, fat=19)
    right_brand = Food(id="off:11", source="off", name="Croustillant Chocolat", brand="Bjorg", kcal=433, protein=9.7, net_carbs=62, fat=14)
    db_path = tmp_path / "brand.db"
    build_foods.write_database(db_path, [(wrong_brand, 500), (right_brand, 100)])
    app = create_app(settings, SQLiteFoodSource(db_path), model)
    client = sign_in(app, app.state.store, "alice@example.com")
    model.answers = [
        {"items": [read("crunchy chocolate oat", brand="Bjorg", amount=60, unit="g", grams_each=1)]},
        choices(0),
    ]
    item = parse(client, "60g crunchy chocolate oat Bjorg").json()["items"][0]
    assert item["food"]["id"] == "off:11"


def test_choose_retries_once_on_empty_choices(client, model):
    model.answers = [
        {"items": [read("pain complet", amount=50, unit="g", grams_each=1)]},
        {"choices": []},
        choices(0),
    ]
    item = parse(client, "50g de pain complet").json()["items"][0]
    assert item["food"]["id"] == "ciqual:2"


def test_time_said_in_the_sentence(client, model):
    model.answers = [{"items": [read("pain complet", time="08:00"), read("pain complet")]}, choices(0, 0)]
    first, second = parse(client, "ce matin à 8h du pain").json()["items"]
    assert (first["time"], second["time"]) == ("08:00", None)


@pytest.mark.parametrize("time", ["8h", "24:00", "08:60", "08:00\n", "", 8, ["08:00"]])
def test_an_unusable_time_is_dropped(client, model, time):
    model.answers = [{"items": [read("pain complet", time=time)]}, choices(0)]
    response = parse(client)
    assert response.status_code == 200
    assert response.json()["items"][0]["time"] is None


def test_correction_keeps_the_time(client, model):
    current = [{"query": "pain", "food_id": "ciqual:2", "quantity": 1, "portion_label": "g", "grams": 30,
                "time": "08:00"}]
    model.answers = [{"items": [read("ignoré", keep=0)]}]
    assert parse(client, "oui", current=current).json()["items"][0]["time"] == "08:00"
    assert model.received[0]["liste_actuelle"][0]["heure_prise"] == "08:00"
    assert parse(client, current=[current[0] | {"time": "8h"}]).status_code == 422
