"""Reads of a creator's posts (docs/API.md §4.6): the list, what changed
since a time, and one post."""

import datetime as dt
import uuid

from django.db.models import QuerySet

from pushit.core.errors import NotFound
from pushit.posts.models import Post
from pushit.users.models import User

# A change saved during the previous request must not be missed (API.md §4.6).
_LOOK_BACK = dt.timedelta(seconds=10)


def posts_of(user: User) -> QuerySet[Post]:
    """Every post and draft, newest first."""
    return (
        Post.objects.filter(user=user)
        .select_related("video")
        .prefetch_related("targets")
    )


def changed_since(user: User, since: dt.datetime | None) -> QuerySet[Post]:
    """All of them without since."""
    posts = posts_of(user)
    return posts if since is None else posts.filter(updated_at__gte=since - _LOOK_BACK)


def get_post(user: User, post_id: uuid.UUID) -> Post:
    return found(posts_of(user).filter(pk=post_id).first())


def found(post: Post | None) -> Post:
    if post is None:
        message = "No such post."
        raise NotFound(message)
    return post
