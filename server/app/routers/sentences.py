from fastapi import APIRouter, HTTPException, Request

from app.deps import FoodsDep, SettingsDep, StoreDep, UserDep, allow
from app.language_model import ModelUnavailable
from app.sentences import ParseIn, Proposal, parse_sentence

router = APIRouter(prefix="/v1", tags=["sentences"])

DAY_SECONDS = 24 * 3600


@router.post("/parse")
def parse(
    body: ParseIn, request: Request, user: UserDep, store: StoreDep, foods: FoodsDep, settings: SettingsDep
) -> Proposal:
    model = request.app.state.language_model
    if model is None:
        raise HTTPException(503, "La saisie en phrase n'est pas activée sur ton serveur. Cherche l'aliment dans la base.")
    if not allow(store, f"ai:{user.id}", settings.ai_requests_per_day, DAY_SECONDS):
        raise HTTPException(429, "Limite de phrases atteinte pour aujourd'hui. Cherche l'aliment dans la base.")
    try:
        return parse_sentence(model, foods, body)
    except ModelUnavailable:
        raise HTTPException(502, "Le modèle ne répond pas. Réessaie, ou cherche l'aliment dans la base.") from None
