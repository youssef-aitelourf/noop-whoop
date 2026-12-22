from typing import Protocol

from app.schemas import Food


class FoodSource(Protocol):
    def get(self, food_id: str) -> Food | None: ...

    def search(self, query: str, limit: int = 40) -> list[Food]: ...


class EmptyFoodSource:
    """Used while the food database is not installed."""

    def get(self, food_id: str) -> Food | None:
        return None

    def search(self, query: str, limit: int = 40) -> list[Food]:
        return []


def open_food_source(path: str) -> FoodSource:
    return EmptyFoodSource()
