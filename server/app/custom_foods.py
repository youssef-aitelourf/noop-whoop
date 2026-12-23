"""Products added by hand. They belong to one account and never reach the shared food database."""

import re
import unicodedata

from fastapi import HTTPException

from app.foods import FoodSource
from app.schemas import CustomFoodIn, Food, Portion
from app.store import Store, utc_now

PREFIX = "custom:"
MAX_CUSTOM_FOODS = 1000


def _plain(text: str) -> str:
    text = unicodedata.normalize("NFKD", text.lower().replace("œ", "oe"))
    text = "".join(char for char in text if not unicodedata.combining(char))
    return " ".join(re.findall(r"[a-z0-9]+", text))


class AccountFoods:
    """The shared database plus the products of one account."""

    def __init__(self, store: Store, shared: FoodSource, user_id: str) -> None:
        self._store = store
        self._shared = shared
        self._user_id = user_id

    def get(self, food_id: str) -> Food | None:
        if not food_id.startswith(PREFIX):
            return self._shared.get(food_id)
        with self._store.read() as db:
            row = db.execute(
                "SELECT food FROM custom_foods WHERE user_id = ? AND id = ?", (self._user_id, food_id)
            ).fetchone()
        return Food.model_validate_json(row["food"]) if row else None

    def search(self, query: str, limit: int = 40) -> list[Food]:
        own = self._search_own(query)[:limit]
        return own + self._shared.search(query, limit)[: limit - len(own)]

    def _search_own(self, query: str) -> list[Food]:
        words = [word.rstrip("s") for word in _plain(query).split()]
        if not words:
            return []
        with self._store.read() as db:
            rows = db.execute(
                "SELECT search_text, food FROM custom_foods WHERE user_id = ? ORDER BY created_at DESC",
                (self._user_id,),
            ).fetchall()
        return [
            Food.model_validate_json(row["food"])
            for row in rows
            if all(f" {word}" in f" {row['search_text']}" for word in words)
        ]

    def by_barcode(self, barcode: str) -> Food | None:
        # The same product can be printed with 12 digits and stored with 13.
        digits = barcode.lstrip("0")
        forms = list(dict.fromkeys([barcode, digits.zfill(13), digits.zfill(8), digits]))
        with self._store.read() as db:
            for form in forms:
                row = db.execute(
                    "SELECT food FROM custom_foods WHERE user_id = ? AND barcode = ? ORDER BY created_at DESC",
                    (self._user_id, form),
                ).fetchone()
                if row:
                    return Food.model_validate_json(row["food"])
        return next((food for form in forms if (food := self._shared.get(f"off:{form}"))), None)


def add(store: Store, user_id: str, body: CustomFoodIn) -> Food:
    if body.protein + body.net_carbs + body.fat + body.alcohol > 105:
        raise HTTPException(422, "Les macros dépassent 100 g pour 100 g. Vérifie les valeurs.")
    if (body.portion_label is None) != (body.portion_grams is None):
        raise HTTPException(422, "Une portion a besoin d'un nom et d'un poids.")
    food = Food(
        id=f"{PREFIX}{body.id}",
        source="custom",
        portions=[Portion(label=body.portion_label, grams=body.portion_grams)] if body.portion_label else [],
        **body.model_dump(include={"name", "brand", "unit", "kcal", "protein", "net_carbs", "fat", "alcohol"}),
    )
    with store.write() as db:
        count = db.execute(
            "SELECT COUNT(*) FROM custom_foods WHERE user_id = ? AND id <> ?", (user_id, food.id)
        ).fetchone()[0]
        if count >= MAX_CUSTOM_FOODS:
            raise HTTPException(422, "Tu as atteint la limite de produits ajoutés.")
        # The same identifier again is a resend after a cut, or a correction.
        db.execute(
            """INSERT OR REPLACE INTO custom_foods (user_id, id, barcode, search_text, food, created_at)
               VALUES (?, ?, ?, ?, ?, ?)""",
            (user_id, food.id, body.barcode, _plain(f"{food.name} {food.brand or ''}"), food.model_dump_json(), utc_now()),
        )
    return food


def remove(store: Store, user_id: str, food_id: str) -> None:
    with store.write() as db:
        deleted = db.execute(
            "DELETE FROM custom_foods WHERE user_id = ? AND id = ?", (user_id, food_id)
        ).rowcount
        if not deleted:
            raise HTTPException(404, "Aliment introuvable.")
        db.execute("DELETE FROM favorites WHERE user_id = ? AND food_id = ?", (user_id, food_id))
