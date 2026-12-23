from fastapi import APIRouter, HTTPException, Request

from app import voice
from app.deps import SettingsDep, StoreDep, UserDep, allow
from app.language_model import ModelUnavailable

router = APIRouter(prefix="/v1", tags=["voice"])

DAY_SECONDS = 24 * 3600


@router.post("/voice")
def transcribe(
    body: voice.VoiceIn, request: Request, user: UserDep, store: StoreDep, settings: SettingsDep
) -> voice.Transcript:
    model = request.app.state.language_model
    if model is None:
        raise HTTPException(503, "La voix n'est pas activée sur ton serveur.")
    try:
        heard = voice.has_voice(voice.samples(body.audio))
    except voice.UnreadableAudio as error:
        raise HTTPException(error.status, str(error)) from None
    if not heard:
        return voice.Transcript(text="")
    if not allow(store, f"ai:{user.id}", settings.ai_requests_per_day, DAY_SECONDS):
        raise HTTPException(429, "Limite de voix atteinte pour aujourd'hui. Écris ta phrase.")
    try:
        return voice.transcribe(model, body)
    except ModelUnavailable:
        raise HTTPException(502, "La transcription ne répond pas. Réessaie.") from None
