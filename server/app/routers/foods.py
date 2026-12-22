from fastapi import APIRouter, HTTPException, Query

from app.deps import FoodsDep
from app.schemas import Food

router = APIRouter(prefix="/v1", tags=["foods"])


@router.get("/foods/search")
def search_foods(foods: FoodsDep, q: str = "", limit: int = Query(40, ge=1, le=60)) -> list[Food]:
    return foods.search(q, limit)


@router.get("/foods/{food_id}")
def get_food(food_id: str, foods: FoodsDep) -> Food:
    food = foods.get(food_id)
    if food is None:
        raise HTTPException(404, "Aliment introuvable.")
    return food
