"""Post.touch, and the typed JSON of a post."""

import datetime as dt

import pytest
import time_machine

from pushit.core.choices import Platform
from pushit.platforms.choices import TikTokPrivacy
from pushit.posts.content import Copy, TikTokSettings
from pushit.posts.models import Post
from tests.posts.factories import PostFactory

pytestmark = pytest.mark.django_db

CREATED = dt.datetime(2026, 11, 12, 15, 48, tzinfo=dt.UTC)
TOUCHED = CREATED + dt.timedelta(hours=1)


def test_touching_a_post_moves_only_its_updated_at() -> None:
    with time_machine.travel(CREATED, tick=False):
        post = PostFactory(caption="kept")
    post.caption = "not saved"

    with time_machine.travel(TOUCHED, tick=False):
        post.touch()

    saved = Post.objects.get(pk=post.pk)
    assert (saved.caption, saved.updated_at) == ("kept", TOUCHED)
    assert post.updated_at == TOUCHED


COPIES = [{"platform": "youtube", "title": "Tour", "text": "For YouTube"}]
TIKTOK = {
    "privacy": "friends",
    "allow_comments": True,
    "allow_duet": False,
    "allow_stitch": False,
    "is_commercial": True,
    "your_brand": True,
    "branded_content": False,
}


def test_json_given_to_a_post_becomes_typed() -> None:
    post = PostFactory(copies=COPIES, tiktok=TIKTOK)

    assert post.copies == [Copy.from_json(COPIES[0])]
    assert post.tiktok == TikTokSettings.from_json(TIKTOK)
    post.tiktok = None
    assert post.tiktok is None


def test_a_post_loads_typed_and_stores_the_same_json() -> None:
    post = PostFactory(copies=COPIES, tiktok=TIKTOK)

    loaded = Post.objects.get(pk=post.pk)

    assert loaded.copies == [Copy(Platform.YOUTUBE, "Tour", "For YouTube")]
    assert loaded.tiktok == TikTokSettings(
        TikTokPrivacy.FRIENDS, True, False, False, True, your_brand=True
    )
    stored = Post.objects.values_list("copies", "tiktok").get(pk=post.pk)
    assert stored == (COPIES, TIKTOK)


def test_a_post_without_tiktok_keeps_none() -> None:
    post = PostFactory(tiktok=None)

    assert Post.objects.get(pk=post.pk).tiktok is None


def test_a_typed_post_passes_the_admin_checks() -> None:
    post = PostFactory(copies=COPIES, tiktok=TIKTOK)

    post.full_clean()

    field = Post._meta.get_field("copies")
    assert field.value_from_object(post) == COPIES
