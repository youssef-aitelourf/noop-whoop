import datetime as dt
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Query, Response

from app import meals
from app.deps import FoodsDep, StoreDep, UserDep
from app.schemas import Day, DayTotals, Entry, EntryIn, EntryPatch, Food, RecentFood

router = APIRouter(prefix="/v1", tags=["meals"])


@router.post("/entries", status_code=201)
def add_entry(
    body: EntryIn, user: UserDep, store: StoreDep, foods: FoodsDep, response: Response
) -> Entry:
    entry, created = meals.add_entry(store, foods, user.id, body)
    if not created:
        response.status_code = 200
    return entry


@router.patch("/entries/{entry_id}")
def change_entry(entry_id: UUID, body: EntryPatch, user: UserDep, store: StoreDep) -> Entry:
    return meals.change_entry(store, user.id, entry_id, body)


@router.delete("/entries/{entry_id}", status_code=204)
def delete_entry(entry_id: UUID, user: UserDep, store: StoreDep) -> None:
    meals.delete_entry(store, user.id, entry_id)


@router.get("/days/{day}")
def get_day(day: dt.date, user: UserDep, store: StoreDep) -> Day:
    return meals.get_day(store, user.id, day)


@router.get("/days")
def get_period(
    first: Annotated[dt.date, Query(alias="from")],
    last: Annotated[dt.date, Query(alias="to")],
    user: UserDep,
    store: StoreDep,
) -> list[DayTotals]:
    return meals.get_period(store, user.id, first, last)


@router.get("/foods/recent")
def recent_foods(user: UserDep, store: StoreDep, foods: FoodsDep) -> list[RecentFood]:
    return meals.recent_foods(store, foods, user.id)


@router.get("/favorites")
def list_favorites(user: UserDep, store: StoreDep, foods: FoodsDep) -> list[Food]:
    return meals.list_favorites(store, foods, user.id)


@router.put("/favorites/{food_id}", status_code=204)
def add_favorite(food_id: str, user: UserDep, store: StoreDep, foods: FoodsDep) -> None:
    meals.add_favorite(store, foods, user.id, food_id)


@router.delete("/favorites/{food_id}", status_code=204)
def remove_favorite(food_id: str, user: UserDep, store: StoreDep) -> None:
    meals.remove_favorite(store, user.id, food_id)
