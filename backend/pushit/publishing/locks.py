"""Locks in one order: the post, then its targets, then a deletion job, as
rescheduling and cancelling take them, so two never wait on each other in a
circle. Nothing is locked while a platform is called."""

import uuid

from django.db.models import QuerySet

from pushit.posts.models import Post, PostTarget


def post_and_target(
    posts: QuerySet[Post], **target: object
) -> tuple[Post | None, PostTarget | None]:
    """The first of `posts`, then its target matching `target`, both locked,
    in a transaction. No post, no target; a post may have no such target."""
    post = posts.select_for_update(of=("self",)).select_related("user").first()
    if post is None:
        return None, None
    return post, post.targets.select_for_update().filter(**target).first()


def by_target_id(target_id: uuid.UUID) -> tuple[Post | None, PostTarget | None]:
    """The target with this id and its post, locked as post_and_target does."""
    return post_and_target(Post.objects.filter(targets__pk=target_id), pk=target_id)
