"""Caption suggestions written by a language model (spec F16), where one is
set up; the templates stand in for whatever it can't give."""

import logging
from typing import Any

import pytest
import requests
from rest_framework.test import APIClient

from pushit.billing.choices import PlanTier
from pushit.billing.models import Subscription
from pushit.captions import writer
from tests.captions.fake_model import COMPLETIONS, KEY, MODEL, URL, FakeModel
from tests.clients import signed_in
from tests.contract import assert_shape
from tests.platforms.fake_http import answer
from tests.users.factories import UserFactory

pytestmark = pytest.mark.django_db

ENDPOINT = "/api/v1/captions/suggestions"
TEMPLATES = {
    "youtube": "Studio tour\n\n#shorts",
    "tiktok": "POV: studio tour #fyp",
    "bluesky": "New short: studio tour",
    "x": "New short: studio tour",
}


@pytest.fixture
def model(settings: Any, monkeypatch: pytest.MonkeyPatch) -> FakeModel:
    settings.CAPTIONS_AI_URL = URL
    settings.CAPTIONS_AI_MODEL = MODEL
    settings.CAPTIONS_AI_KEY = KEY
    settings.CAPTIONS_AI_DAILY = 3
    fake = FakeModel(
        variants={
            "youtube": "A walk through the studio. #shorts #studio",
            "tiktok": "come see where it all happens #studio #fyp",
        }
    )
    monkeypatch.setattr(writer, "_HTTP", fake)
    return fake


@pytest.fixture
def pro() -> APIClient:
    user = UserFactory()
    Subscription.objects.create(user=user, tier=PlanTier.PRO)
    return signed_in(user)


def suggest(client: APIClient, platforms: list[str], caption: str = "Studio tour"):
    response = client.post(
        ENDPOINT, {"caption": caption, "platforms": platforms}, format="json"
    )
    assert response.status_code == 200, response.json()
    return {item["platform"]: item["text"] for item in response.json()}


def test_each_platform_gets_the_model_s_variant(pro, model: FakeModel) -> None:
    response = pro.post(
        ENDPOINT,
        {"caption": "Studio tour", "platforms": ["tiktok", "youtube"]},
        format="json",
    )

    assert_shape(response.json(), "captions_suggestions.json")
    assert response.json() == [
        {"platform": "youtube", "text": "A walk through the studio. #shorts #studio"},
        {"platform": "tiktok", "text": "come see where it all happens #studio #fyp"},
    ]
    assert len(model.asked) == 1, "one request for every platform"


def test_the_model_is_asked_for_each_platform_within_its_limit(
    pro, model: FakeModel
) -> None:
    suggest(pro, ["youtube", "bluesky", "x"])

    (asked,) = model.asked
    assert asked["model"] == MODEL
    assert model.headers()["Authorization"] == f"Bearer {KEY}"
    prompt = model.prompt()
    assert "Studio tour" in prompt
    assert "youtube (at most 5000 characters)" in prompt
    assert "bluesky (at most 300 characters)" in prompt
    assert "x (at most 280 characters)" in prompt
    assert "tiktok" not in prompt
    assert "same language" in prompt


def test_a_service_without_a_key_gets_none(
    pro, model: FakeModel, settings: Any
) -> None:
    """Ollama, on the developer's machine."""
    settings.CAPTIONS_AI_KEY = ""

    suggest(pro, ["youtube"])

    assert "Authorization" not in model.headers()


def test_a_reply_in_a_code_block_is_read(pro, model: FakeModel) -> None:
    model.reply = (
        'Here you go:\n```json\n{"youtube": "A walk through the studio. #shorts"}\n```'
    )

    assert suggest(pro, ["youtube"]) == {
        "youtube": "A walk through the studio. #shorts"
    }


@pytest.mark.parametrize(
    "variant",
    [None, "", "   ", 42, ["a list"], "x" * 281],
    ids=["missing", "empty", "blank", "number", "list", "too-long"],
)
def test_a_variant_that_doesn_t_fit_is_the_template(
    pro, model: FakeModel, variant: Any
) -> None:
    model.variants = {"youtube": "A walk through the studio. #shorts"}
    if variant is not None:
        model.variants["x"] = variant

    texts = suggest(pro, ["youtube", "x"])

    assert texts == {
        "youtube": "A walk through the studio. #shorts",
        "x": TEMPLATES["x"],
    }


def test_a_variant_too_long_as_tiktok_counts_is_the_template(
    pro, model: FakeModel
) -> None:
    model.variants = {"tiktok": "\N{GRINNING FACE}" * 1101}  # an emoji is two

    assert suggest(pro, ["tiktok"]) == {"tiktok": TEMPLATES["tiktok"]}


def test_a_variant_is_trimmed(pro, model: FakeModel) -> None:
    model.variants = {"x": "  Studio tour, start to finish.\n"}

    assert suggest(pro, ["x"]) == {"x": "Studio tour, start to finish."}


@pytest.mark.parametrize(
    "failure",
    [
        answer(503),
        answer(401, {"error": {"message": "Invalid API key"}}),
        answer(200, {"choices": []}),
        answer(200, b"not json"),
        requests.ReadTimeout("no answer"),
    ],
    ids=["outage", "refused", "no-choice", "not-json", "timeout"],
)
def test_a_service_that_fails_leaves_the_templates(
    pro, model: FakeModel, failure: Any, caplog: pytest.LogCaptureFixture
) -> None:
    model.fail("POST", COMPLETIONS, failure)

    with caplog.at_level(logging.WARNING):
        texts = suggest(pro, ["youtube", "tiktok"])

    assert texts == {"youtube": TEMPLATES["youtube"], "tiktok": TEMPLATES["tiktok"]}
    assert "caption" in caplog.text.lower()
    assert KEY not in caplog.text


@pytest.mark.parametrize("reply", ["Sorry, I can't.", '["a", "list"]', "{broken"])
def test_a_reply_that_isn_t_an_object_leaves_the_templates(
    pro, model: FakeModel, reply: str
) -> None:
    model.reply = reply

    assert suggest(pro, ["youtube"]) == {"youtube": TEMPLATES["youtube"]}


def test_an_empty_caption_is_not_sent(pro, model: FakeModel) -> None:
    suggest(pro, ["bluesky"], caption="  ")

    assert model.asked == []


def test_no_platforms_is_not_sent(pro, model: FakeModel) -> None:
    assert suggest(pro, []) == {}
    assert model.asked == []


def test_past_the_daily_number_the_templates_answer(pro, model: FakeModel) -> None:
    """A free service's quota is shared by every creator on the server."""
    for _ in range(3):
        suggest(pro, ["youtube"])

    assert suggest(pro, ["youtube"]) == {"youtube": TEMPLATES["youtube"]}
    assert len(model.asked) == 3


def test_the_daily_number_is_each_creator_s(model: FakeModel) -> None:
    first, second = UserFactory(), UserFactory()
    for user in (first, second):
        Subscription.objects.create(user=user, tier=PlanTier.PRO)
    for _ in range(3):
        suggest(signed_in(first), ["youtube"])

    texts = suggest(signed_in(second), ["youtube"])

    assert texts == {"youtube": "A walk through the studio. #shorts #studio"}


def test_without_a_model_set_up_nothing_is_sent(
    pro, model: FakeModel, settings: Any
) -> None:
    settings.CAPTIONS_AI_URL = ""
    settings.CAPTIONS_AI_MODEL = ""

    assert suggest(pro, ["youtube"]) == {"youtube": TEMPLATES["youtube"]}
    assert model.asked == []
