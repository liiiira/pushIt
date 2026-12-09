"""docs/API.md §4.6: posts and drafts."""

from django.urls import path

from pushit.posts.views import (
    DraftsView,
    DraftView,
    PostCancelView,
    PostScheduleView,
    PostsView,
    PostView,
)

urlpatterns = [
    path("posts", PostsView.as_view(), name="posts"),
    path("posts/<uuid:post_id>", PostView.as_view(), name="post"),
    path(
        "posts/<uuid:post_id>/schedule",
        PostScheduleView.as_view(),
        name="post-schedule",
    ),
    path("posts/<uuid:post_id>/cancel", PostCancelView.as_view(), name="post-cancel"),
    path("drafts", DraftsView.as_view(), name="drafts"),
    path("drafts/<uuid:draft_id>", DraftView.as_view(), name="draft"),
]
