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


class OpenRouterModel:
    def __init__(self, settings: Settings, client: httpx.Client | None = None) -> None:
        self._key = settings.openrouter_api_key
        self._model = settings.ai_model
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
            response = self._client.post(URL, json=body, headers={"Authorization": f"Bearer {self._key}"})
            response.raise_for_status()
            answer = json.loads(response.json()["choices"][0]["message"]["content"])
        except (httpx.HTTPError, ValueError, KeyError, IndexError, TypeError) as error:
            # `from None`: the original error can hold the sentence.
            raise ModelUnavailable(type(error).__name__) from None
        if not isinstance(answer, dict):
            raise ModelUnavailable("not an object")
        return answer


def open_language_model(settings: Settings) -> LanguageModel | None:
    return OpenRouterModel(settings) if settings.openrouter_api_key else None
