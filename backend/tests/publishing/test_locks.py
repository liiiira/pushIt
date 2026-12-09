"""One way to lock a post and one of its targets: the post first."""

import uuid

import pytest
from django.db import connection, transaction
from django.test.utils import CaptureQueriesContext

from pushit.core.choices import Platform
from pushit.posts.models import Post
from pushit.publishing.locks import by_target_id, post_and_target
from tests.posts.factories import PostFactory, TargetFactory

pytestmark = pytest.mark.django_db


def test_the_post_is_locked_before_its_target() -> None:
    target = TargetFactory(platform=Platform.YOUTUBE)

    with transaction.atomic(), CaptureQueriesContext(connection) as queries:
        post, locked = post_and_target(
            Post.objects.filter(pk=target.post_id), platform=Platform.YOUTUBE
        )

    assert (post, locked) == (target.post, target)
    locks = [q["sql"] for q in queries.captured_queries if "FOR UPDATE" in q["sql"]]
    assert [sql.split(" FROM ")[1].split()[0] for sql in locks] == [
        '"posts_post"',
        '"posts_posttarget"',
    ]


def test_a_target_the_post_does_not_have_is_none() -> None:
    target = TargetFactory(platform=Platform.YOUTUBE)

    with transaction.atomic():
        post, locked = post_and_target(
            Post.objects.filter(pk=target.post_id), platform=Platform.TIKTOK
        )

    assert (post, locked) == (target.post, None)


def test_no_post_means_no_target() -> None:
    other = PostFactory()
    TargetFactory(post=other)

    with transaction.atomic():
        found = post_and_target(Post.objects.none(), platform=Platform.YOUTUBE)

    assert found == (None, None)


def test_by_target_id_gives_the_target_and_its_post() -> None:
    target = TargetFactory()
    TargetFactory(post=target.post, platform=Platform.TIKTOK)

    with transaction.atomic():
        found = by_target_id(target.pk)

    assert found == (target.post, target)


def test_by_an_unknown_target_id_nothing() -> None:
    with transaction.atomic():
        assert by_target_id(uuid.uuid4()) == (None, None)
