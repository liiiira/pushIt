"""Data migrations of posts."""

from importlib import import_module

import pytest
from django.db import connection
from django.db.migrations.loader import MigrationLoader

from pushit.core.choices import Platform
from pushit.posts.content import Copy
from tests.posts.factories import PostFactory

pytestmark = pytest.mark.django_db

post_title = import_module("pushit.posts.migrations.0003_post_title")


def test_titles_move_from_the_copies_to_the_post() -> None:
    titled = PostFactory(
        copies=[
            {"platform": "tiktok", "title": "Never used", "text": "TikTok's"},
            {"platform": "youtube", "title": " Tour ", "text": "YouTube's"},
        ]
    )
    plain = PostFactory()

    # The models as the migration sees them: copies are plain JSON there.
    state = MigrationLoader(connection).project_state(("posts", "0003_post_title"))
    post_title.move_titles(state.apps, None)

    titled.refresh_from_db()
    plain.refresh_from_db()
    assert titled.title == "Tour"
    assert titled.copies == [
        Copy(Platform.TIKTOK, None, "TikTok's"),
        Copy(Platform.YOUTUBE, None, "YouTube's"),
    ]
    assert (plain.title, plain.copies) == ("", [])
