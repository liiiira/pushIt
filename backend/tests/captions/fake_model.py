"""A language model behind OpenAI's chat completions, as Groq, OpenRouter,
Gemini, Mistral and Ollama all offer it, answering over a fake HTTP client."""

import json
from dataclasses import dataclass, field
from typing import Any

import requests

from tests.platforms.fake_http import Failures, answer

URL = "https://models.example/openai/v1"
COMPLETIONS = f"{URL}/chat/completions"
MODEL = "small-model"
KEY = "sk-model-key"


@dataclass
class FakeModel(Failures):
    """Answers each request with `reply`: the variants as JSON unless set."""

    variants: dict[str, Any] = field(default_factory=dict)
    reply: str | None = None
    # The JSON bodies it was sent.
    asked: list[dict] = field(default_factory=list)

    def _answer(self, method: str, url: str, kwargs: dict) -> requests.Response:
        assert (method, url) == ("POST", COMPLETIONS), url
        self.asked.append(kwargs["json"])
        content = self.reply if self.reply is not None else json.dumps(self.variants)
        message = {"role": "assistant", "content": content}
        return answer(200, {"choices": [{"index": 0, "message": message}]})

    def headers(self) -> dict[str, str]:
        (*_, kwargs) = self.calls[-1]
        return kwargs.get("headers", {})

    def prompt(self) -> str:
        """Every message of the last request, as one text."""
        return "\n".join(message["content"] for message in self.asked[-1]["messages"])
