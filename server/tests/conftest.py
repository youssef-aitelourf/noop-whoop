import uuid
from collections.abc import Iterator

import pytest
from fastapi.testclient import TestClient

from app import security
from app.config import Settings
from app.main import create_app
from app.schemas import Food, Portion
from app.store import Store, utc_now

PASSWORD = "mot-de-passe-de-test"

CREAM_CHEESE = Food(
    id="off:1", source="off", name="Fromage à tartiner nature", brand="Exemple",
    kcal=225, protein=5.4, net_carbs=4.3, fat=21, portions=[Portion(label="portion", grams=30)],
)
BREAD = Food(
    id="ciqual:2", source="ciqual", name="Pain complet",
    kcal=245, protein=9, net_carbs=44, fat=2, portions=[Portion(label="tranche", grams=35)],
)


class FakeFoods:
    def __init__(self, *foods: Food) -> None:
        self.by_id = {food.id: food for food in foods}

    def get(self, food_id: str) -> Food | None:
        return self.by_id.get(food_id)

    def search(self, query: str, limit: int = 40) -> list[Food]:
        return [food for food in self.by_id.values() if query.lower() in food.name.lower()][:limit]


@pytest.fixture(autouse=True)
def fast_passwords(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(security, "PBKDF2_ITERATIONS", 1000)


@pytest.fixture
def foods() -> FakeFoods:
    return FakeFoods(CREAM_CHEESE, BREAD)


@pytest.fixture
def settings(tmp_path) -> Settings:
    return Settings(
        _env_file=None,
        database_path=str(tmp_path / "noop.db"),
        foods_path=str(tmp_path / "foods.db"),
        backups_dir=str(tmp_path / "backups"),
        raw_dir=str(tmp_path / "raw"),
    )


@pytest.fixture
def app(settings: Settings, foods: FakeFoods):
    return create_app(settings, foods)


@pytest.fixture
def store(app) -> Store:
    return app.state.store


def add_user(store: Store, email: str) -> str:
    user_id = str(uuid.uuid4())
    with store.write() as db:
        db.execute(
            "INSERT INTO users (id, email, password_hash, created_at) VALUES (?, ?, ?, ?)",
            (user_id, email, security.hash_password(PASSWORD), utc_now()),
        )
    return user_id


@pytest.fixture
def anonymous(app) -> Iterator[TestClient]:
    with TestClient(app) as client:
        yield client


def sign_in(app, store: Store, email: str) -> TestClient:
    add_user(store, email)
    client = TestClient(app)
    token = client.post("/v1/auth/login", json={"email": email, "password": PASSWORD}).json()["token"]
    client.headers["Authorization"] = f"Bearer {token}"
    return client


@pytest.fixture
def client(app, store: Store) -> TestClient:
    return sign_in(app, store, "alice@example.com")


@pytest.fixture
def other_client(app, store: Store) -> TestClient:
    return sign_in(app, store, "bob@example.com")
