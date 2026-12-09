"""Post.touch: GET posts?updated_since sees a post whose targets changed."""

import datetime as dt

import pytest
import time_machine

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
