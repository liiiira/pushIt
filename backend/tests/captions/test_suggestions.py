"""Caption suggestions (docs/API.md §4.7; spec F16): templates for now."""

import pytest
from rest_framework.test import APIClient

from pushit.billing.choices import PlanTier
from pushit.billing.models import Subscription
from tests.contract import assert_shape
from tests.users.factories import UserFactory

pytestmark = pytest.mark.django_db

URL = "/api/v1/captions/suggestions"


@pytest.fixture
def pro() -> APIClient:
    user = UserFactory()
    Subscription.objects.create(user=user, tier=PlanTier.PRO)
    client = APIClient()
    client.force_authenticate(user)
    return client


def suggest(client: APIClient, caption: str, platforms: list[str]):
    return client.post(URL, {"caption": caption, "platforms": platforms}, format="json")


def test_one_variant_per_platform_in_platform_order(pro) -> None:
    response = suggest(pro, "  First light.  ", ["tiktok", "youtube"])

    assert response.status_code == 200
    assert_shape(response.json(), "captions_suggestions.json")
    assert response.json() == [
        {"platform": "youtube", "text": "First light.\n\n#shorts"},
        {"platform": "tiktok", "text": "POV: first light. #fyp"},
    ]


def test_every_platform_has_its_template(pro) -> None:
    platforms = [
        "youtube",
        "instagram",
        "tiktok",
        "facebook",
        "threads",
        "linkedin",
        "bluesky",
        "x",
    ]

    texts = {
        s["platform"]: s["text"] for s in suggest(pro, "Studio tour", platforms).json()
    }

    assert texts == {
        "youtube": "Studio tour\n\n#shorts",
        "instagram": "Studio tour Save it for later.\n\n#reels #creator",
        "tiktok": "POV: studio tour #fyp",
        "facebook": "Studio tour What would you add?",
        "threads": "Quick one: studio tour",
        "linkedin": "Behind the scenes: studio tour",
        "bluesky": "New short: studio tour",
        "x": "New short: studio tour",
    }


def test_braces_in_a_caption_are_kept(pro) -> None:
    response = suggest(pro, "Use {base} and {0}", ["threads"])

    assert response.json()[0]["text"] == "Quick one: use {base} and {0}"


def test_no_platforms_gives_none(pro) -> None:
    response = suggest(pro, "First light.", [])

    assert (response.status_code, response.json()) == (200, [])


def test_an_empty_caption_still_gets_templates(pro) -> None:
    response = suggest(pro, "", ["threads"])

    assert response.json() == [{"platform": "threads", "text": "Quick one: "}]


def test_a_plan_without_caption_variants_is_refused() -> None:
    client = APIClient()
    client.force_authenticate(UserFactory())

    response = suggest(client, "First light.", ["youtube"])

    assert (response.status_code, response.json()["error"]["code"]) == (
        403,
        "limit_reached",
    )


@pytest.mark.parametrize(
    "body",
    [
        {"caption": "x", "platforms": ["myspace"]},
        {"platforms": ["youtube"]},
        {"caption": "x"},
    ],
)
def test_a_malformed_request_is_refused(pro, body: dict) -> None:
    response = pro.post(URL, body, format="json")

    assert (response.status_code, response.json()["error"]["code"]) == (
        400,
        "validation",
    )


def test_signing_in_is_required() -> None:
    assert suggest(APIClient(), "x", ["youtube"]).status_code == 401
