"""Calls to the language model, through OpenRouter. Nothing sent or received is ever logged."""

import json
from typing import Any, Protocol

import httpx

from app.config import Settings

URL = "https://openrouter.ai/api/v1/chat/completions"


class ModelUnavailable(Exception):
    """The model did not answer, or answered something unusable."""


class LanguageModel(Protocol):
    def answer(self, instructions: str, content: str, schema: dict[str, Any]) -> dict[str, Any]: ...

    def reply(self, model: str, instructions: str, messages: list[dict[str, str]]) -> str: ...

    def transcribe(self, audio_base64: str, format: str, instructions: str) -> str: ...


class OpenRouterModel:
    def __init__(self, settings: Settings, client: httpx.Client | None = None) -> None:
        self._key = settings.openrouter_api_key
        self._model = settings.ai_model
        self._voice_model = settings.voice_model
        self._client = client or httpx.Client(timeout=httpx.Timeout(25, connect=5))

    def answer(self, instructions: str, content: str, schema: dict[str, Any]) -> dict[str, Any]:
        body = {
            "model": self._model,
            "messages": [
                {"role": "system", "content": instructions},
                {"role": "user", "content": content},
            ],
            "response_format": {
                "type": "json_schema",
                "json_schema": {"name": "answer", "strict": True, "schema": schema},
            },
            # Only providers that keep nothing and that respect the answer format.
            "provider": {"zdr": True, "require_parameters": True},
            "reasoning": {"enabled": False},
            "temperature": 0,
            "max_tokens": 2000,
        }
        try:
            answer = json.loads(self._complete(body))
        except (ValueError, TypeError) as error:
            raise ModelUnavailable(type(error).__name__) from None
        if not isinstance(answer, dict):
            raise ModelUnavailable("not an object")
        return answer

    def reply(self, model: str, instructions: str, messages: list[dict[str, str]]) -> str:
        body = {
            "model": model,
            "messages": [{"role": "system", "content": instructions}, *messages],
            # Health data: only providers that keep nothing.
            "provider": {"zdr": True},
            # No temperature: some models refuse it.
            "reasoning": {"effort": "low"},
            "max_tokens": 2000,
        }
        # A written answer takes longer than a sentence to read.
        text = self._complete(body, timeout=httpx.Timeout(25, connect=5, read=60))
        if not isinstance(text, str) or not text.strip():
            raise ModelUnavailable("empty answer")
        return text.strip()

    def transcribe(self, audio_base64: str, format: str, instructions: str) -> str:
        """The words said, "" when there are none."""
        audio = {"type": "input_audio", "input_audio": {"data": audio_base64, "format": format}}
        schema = {
            "type": "object",
            # Asked first: on silence, the model otherwise makes a sentence up.
            "properties": {"speech": {"type": "boolean"}, "text": {"type": "string"}},
            "required": ["speech", "text"],
            "additionalProperties": False,
        }
        body = {
            "model": self._voice_model,
            "messages": [{"role": "system", "content": instructions}, {"role": "user", "content": [audio]}],
            "response_format": {
                "type": "json_schema",
                "json_schema": {"name": "answer", "strict": True, "schema": schema},
            },
            "provider": {"zdr": True, "require_parameters": True},
            # No temperature: no zero-retention endpoint of the voice model supports it.
            "reasoning": {"effort": "low"},
            # A minute of speech, and the reasoning before it.
            "max_tokens": 4000,
        }
        try:
            answer = json.loads(self._complete(body, timeout=httpx.Timeout(25, connect=5, read=40)))
            text = answer["text"] if answer["speech"] is True else ""
        except (ValueError, KeyError, TypeError) as error:
            raise ModelUnavailable(type(error).__name__) from None
        if not isinstance(text, str):
            raise ModelUnavailable("not a text")
        return text.strip()

    def _complete(self, body: dict[str, Any], **options: Any) -> Any:
        """The content of the first choice."""
        headers = {"Authorization": f"Bearer {self._key}"}
        try:
            response = self._client.post(URL, json=body, headers=headers, **options)
            response.raise_for_status()
            return response.json()["choices"][0]["message"]["content"]
        except (httpx.HTTPError, ValueError, KeyError, IndexError, TypeError) as error:
            # `from None`: the original error can hold what was sent.
            raise ModelUnavailable(type(error).__name__) from None


def open_language_model(settings: Settings) -> LanguageModel | None:
    return OpenRouterModel(settings) if settings.openrouter_api_key else None
