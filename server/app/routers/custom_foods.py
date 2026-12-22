from typing import Annotated

from fastapi import APIRouter, HTTPException, Path

from app import custom_foods
from app.deps import FoodsDep, StoreDep, UserDep
from app.schemas import CustomFoodIn, Food

router = APIRouter(prefix="/v1", tags=["custom foods"])


@router.put("/custom-foods")
def add_custom_food(body: CustomFoodIn, user: UserDep, store: StoreDep) -> Food:
    return custom_foods.add(store, user.id, body)


@router.delete("/custom-foods/{food_id}", status_code=204)
def remove_custom_food(food_id: str, user: UserDep, store: StoreDep) -> None:
    custom_foods.remove(store, user.id, food_id)


@router.get("/foods/barcode/{barcode}")
def find_barcode(barcode: Annotated[str, Path(pattern=r"^\d{8,14}$")], foods: FoodsDep) -> Food:
    food = foods.by_barcode(barcode)
    if food is None:
        raise HTTPException(404, "Produit inconnu.")
    return food
