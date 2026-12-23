import array
import base64
import io
import json
import logging
import wave

import httpx
import pytest

from app.config import Settings
from app.language_model import ModelUnavailable, OpenRouterModel
from app.main import create_app
from app.voice import MAX_AUDIO_BYTES, cut
from tests.conftest import FakeFoods, sign_in


class FakeModel:
    """Gives prepared transcripts and remembers what it received."""

    def __init__(self) -> None:
        self.texts: list = []
        self.received: list[tuple[str, str, str]] = []

    def answer(self, instructions, content, schema):
        return {"items": []}

    def reply(self, model, instructions, messages):
        raise AssertionError("no coach here")

    def transcribe(self, audio_base64, format, instructions):
        self.received.append((audio_base64, format, instructions))
        text = self.texts.pop(0)
        if isinstance(text, Exception):
            raise text
        return text


def recording(*parts: tuple[int, float], rate=16000, channels=1) -> bytes:
    """Parts of (loudness, seconds), as a square wave."""
    pcm = array.array("h")
    for loudness, seconds in parts:
        pcm.extend(loudness if n // 40 % 2 else -loudness for n in range(int(seconds * rate) * channels))
    file = io.BytesIO()
    with wave.open(file, "wb") as out:
        out.setnchannels(channels)
        out.setsampwidth(2)
        out.setframerate(rate)
        out.writeframes(pcm.tobytes())
    return file.getvalue()


def encoded(audio: bytes) -> str:
    return base64.b64encode(audio).decode()


SPOKEN = encoded(recording((60, 0.3), (3000, 0.6), (60, 0.3)))


def wav(size: int | None = None) -> str:
    """Someone speaking; with `size`, followed by silence up to that many bytes."""
    if size is None:
        return SPOKEN
    spoken = base64.b64decode(SPOKEN)[44:]
    file = io.BytesIO()
    with wave.open(file, "wb") as out:
        out.setparams((1, 2, 16000, 0, "NONE", ""))
        out.writeframes(spoken + bytes((size - 44) // 2 * 2 - len(spoken)))
    return encoded(file.getvalue().ljust(size, b"\0"))


@pytest.fixture
def model() -> FakeModel:
    return FakeModel()


@pytest.fixture
def app(settings: Settings, model: FakeModel):
    return create_app(settings, FakeFoods(), model)


def say(client, **values):
    return client.post("/v1/voice", json={"audio": wav(), "format": "wav", "purpose": "meal", "language": "fr"} | values)


def test_transcript(client, model):
    model.texts = ["  150 g de Skyr.  "]
    response = say(client)
    assert (response.status_code, response.json()) == (200, {"text": "150 g de Skyr."})
    audio, format, instructions = model.received[0]
    assert (audio, format) == (wav(), "wav")
    assert "mangé" in instructions and "le français" in instructions


def test_the_coach_in_english(client, model):
    model.texts = ["How did I sleep?"]
    assert say(client, purpose="coach", language="en").status_code == 200
    assert "mangé" not in model.received[0][2] and "l'anglais" in model.received[0][2]


@pytest.mark.parametrize(
    "parts",
    [[(0, 2)], [(60, 2)], [(1500, 2)], [(60, 1), (90, 1)], [(60, 1), (5000, 0.05), (60, 1)], [(3000, 0.01)]],
    ids=["silence", "quiet room", "loud fan", "slightly louder", "a click", "too short"],
)
def test_a_recording_without_a_voice_is_not_sent(client, model, parts):
    assert say(client, audio=encoded(recording(*parts))).json() == {"text": ""}
    assert model.received == []


def test_a_quiet_voice_is_sent(client, model):
    model.texts = ["Un skyr."]
    assert say(client, audio=encoded(recording((5, 0.3), (120, 0.5), (5, 0.3)))).json() == {"text": "Un skyr."}


@pytest.mark.parametrize("options", [{"rate": 8000}, {"channels": 2}])
def test_another_wav_format_is_refused(client, model, options):
    assert say(client, audio=encoded(recording((3000, 1), **options))).status_code == 422


def test_a_made_up_text_is_dropped(settings):
    reply = answered('{"speech": false, "text": "100 g de thon"}')
    assert openrouter(settings, lambda request: reply).transcribe("QUJD", "wav", "a") == ""


def test_nothing_said(client, model):
    model.texts = [""]
    assert say(client).json() == {"text": ""}


@pytest.mark.parametrize(("purpose", "limit"), [("meal", 500), ("coach", 2000)])
def test_long_text_is_cut_between_words(client, model, purpose, limit):
    model.texts = ["pomme " * 500]
    text = say(client, purpose=purpose).json()["text"]
    assert limit - 6 < len(text) <= limit
    assert set(text.split()) == {"pomme"}


def test_cut():
    assert cut("abc def", 7) == "abc def"
    assert cut("abc def", 3) == "abc"
    assert cut("abc def", 5) == "abc"
    assert cut("abcdefgh", 3) == "abc"


@pytest.mark.parametrize(
    "audio",
    ["", "not base64!", "é", wav()[:-1], wav() + "\n", base64.b64encode(b"ID3" + bytes(60)).decode(),
     base64.b64encode(b"RIFF" + bytes(60)).decode(), base64.b64encode(b"RIFF0000WAVE").decode()],
)
def test_unreadable_audio(client, model, audio):
    response = say(client, audio=audio)
    assert response.status_code == 422
    assert "Enregistrement" in response.json()["detail"]
    assert model.received == []


def test_the_largest_audio_is_accepted(client, model):
    model.texts = ["oui"]
    assert say(client, audio=wav(MAX_AUDIO_BYTES)).status_code == 200


@pytest.mark.parametrize("size", [MAX_AUDIO_BYTES + 1, MAX_AUDIO_BYTES + 100_000])
def test_too_large(client, model, size):
    response = say(client, audio=wav(size))
    assert response.status_code == 413
    assert response.json()["detail"] == "Envoi trop volumineux."
    assert model.received == []


def test_only_this_path_takes_a_large_body(client):
    body = {"text": "a" * 70_000, "local_time": "12:00"}
    assert client.post("/v1/parse", json=body).status_code == 413


@pytest.mark.parametrize(
    "values", [{"format": "mp3"}, {"purpose": "other"}, {"language": "de"}, {"extra": 1}, {"audio": None}]
)
def test_bad_requests(client, model, values):
    assert say(client, **values).status_code == 422


def test_signed_out(anonymous):
    assert say(anonymous).status_code == 401


def test_daily_limit_is_shared_with_sentences(settings, model):
    settings.ai_requests_per_day = 1
    app = create_app(settings, FakeFoods(), model)
    client = sign_in(app, app.state.store, "alice@example.com")
    assert client.post("/v1/parse", json={"text": "pain", "local_time": "12:00"}).status_code == 200
    assert say(client).status_code == 429
    assert model.received == []


def test_without_a_key(settings):
    app = create_app(settings, FakeFoods())
    client = sign_in(app, app.state.store, "alice@example.com")
    assert say(client).status_code == 503


def test_model_failure_logs_nothing_said(client, model, caplog):
    caplog.set_level(logging.DEBUG)
    model.texts = [ModelUnavailable("x")]
    assert say(client).status_code == 502
    assert wav() not in caplog.text


def openrouter(settings: Settings, handler) -> OpenRouterModel:
    settings.openrouter_api_key = "test-key"
    return OpenRouterModel(settings, httpx.Client(transport=httpx.MockTransport(handler)))


def answered(content) -> httpx.Response:
    return httpx.Response(200, json={"choices": [{"message": {"content": content}}]})


def test_openrouter_request(settings):
    seen = {}

    def handler(request: httpx.Request) -> httpx.Response:
        seen["body"] = json.loads(request.content)
        seen["auth"] = request.headers["authorization"]
        seen["timeout"] = request.extensions["timeout"]["read"]
        return answered('{"speech": true, "text": " bonjour "}')

    assert openrouter(settings, handler).transcribe("QUJD", "wav", "consignes") == "bonjour"
    assert seen["auth"] == "Bearer test-key"
    assert seen["timeout"] == 40
    # The whole body: in particular no temperature, which no zero-retention endpoint of the model takes.
    assert seen["body"] == {
        "model": "google/gemini-3.8-flash",
        "messages": [
            {"role": "system", "content": "consignes"},
            {"role": "user", "content": [{"type": "input_audio", "input_audio": {"data": "QUJD", "format": "wav"}}]},
        ],
        "response_format": {
            "type": "json_schema",
            "json_schema": {
                "name": "answer",
                "strict": True,
                "schema": {
                    "type": "object",
                    "properties": {"speech": {"type": "boolean"}, "text": {"type": "string"}},
                    "required": ["speech", "text"],
                    "additionalProperties": False,
                },
            },
        },
        "provider": {"zdr": True, "require_parameters": True},
        "reasoning": {"effort": "low"},
        "max_tokens": 4000,
    }


@pytest.mark.parametrize(
    "response",
    [httpx.Response(500), httpx.Response(200, text="?"), answered(None), answered("[]"), answered("{}"),
     answered('{"speech": true, "text": 3}'), answered('{"text": "coup')],
)
def test_openrouter_failures(settings, response):
    with pytest.raises(ModelUnavailable):
        openrouter(settings, lambda request: response).transcribe("QUJD", "wav", "a")
