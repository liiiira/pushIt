"""Activity items about a post, with its push."""

from pushit.activity.choices import ActivityKind
from pushit.activity.services import record_and_notify
from pushit.posts.models import Post
from pushit.posts.rules import title_of


def tell(
    post: Post,
    kind: ActivityKind,
    *,
    platform: str = "",
    platform_count: int | None = None,
) -> None:
    record_and_notify(
        post.user,
        kind,
        post_id=post.pk,
        post_title=title_of(post.caption, post.copies),
        platform=platform,
        platform_count=platform_count,
    )
