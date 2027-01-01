import uuid

from django.utils import timezone
from drf_spectacular.utils import OpenApiParameter, extend_schema
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from pushit.core.errors import ValidationFailed
from pushit.core.serializers import validated
from pushit.posts import selectors, services
from pushit.posts.models import Post
from pushit.posts.serializers import (
    DraftSerializer,
    PostListSerializer,
    PostSerializer,
    PostsQuerySerializer,
    SchedulePostSerializer,
    ScheduleSerializer,
    draft_from,
    schedule_from,
)

_KEY_HEADER = "Idempotency-Key"
_KEY_MAX_LENGTH = Post._meta.get_field("idempotency_key").max_length


class PostsView(APIView):
    @extend_schema(
        operation_id="posts_list",
        parameters=[PostsQuerySerializer],
        responses=PostListSerializer,
    )
    def get(self, request: Request) -> Response:
        query = validated(PostsQuerySerializer, request.query_params)
        # Before reading: a change made meanwhile is in the next answer too.
        as_of = timezone.now()
        since = query["updated_since"]
        answer = {
            "ids": selectors.posts_of(request.user).values_list("pk", flat=True),
            "posts": selectors.changed_since(request.user, since),
            "as_of": as_of,
        }
        return Response(PostListSerializer(answer).data)

    @extend_schema(
        request=SchedulePostSerializer,
        responses={201: PostSerializer},
        parameters=[
            OpenApiParameter(
                _KEY_HEADER, str, location=OpenApiParameter.HEADER, required=True
            )
        ],
    )
    def post(self, request: Request) -> Response:
        data = validated(SchedulePostSerializer, request.data)
        post = services.schedule_post(
            request.user,
            draft_from(data["draft"]),
            key=_required_key_of(request),
            draft_id=data["draft_id"],
        )
        return Response(PostSerializer(post).data, status=201)


class PostView(APIView):
    @extend_schema(responses=PostSerializer)
    def get(self, request: Request, post_id: uuid.UUID) -> Response:
        post = selectors.get_post(request.user, post_id)
        return Response(PostSerializer(post).data)


class PostScheduleView(APIView):
    @extend_schema(request=ScheduleSerializer, responses=PostSerializer)
    def put(self, request: Request, post_id: uuid.UUID) -> Response:
        data = validated(ScheduleSerializer, request.data)
        schedule = schedule_from(data)
        post = services.reschedule_post(request.user, post_id, schedule)
        return Response(PostSerializer(post).data)


class PostCancelView(APIView):
    @extend_schema(request=None, responses={204: None})
    def post(self, request: Request, post_id: uuid.UUID) -> Response:
        services.cancel_post(request.user, post_id)
        return Response(status=204)


class DraftsView(APIView):
    @extend_schema(
        request=DraftSerializer,
        responses={201: PostSerializer},
        parameters=[
            OpenApiParameter(_KEY_HEADER, str, location=OpenApiParameter.HEADER)
        ],
    )
    def post(self, request: Request) -> Response:
        data = validated(DraftSerializer, request.data)
        key = _key_of(request)
        post = services.save_draft(request.user, draft_from(data), key=key)
        return Response(PostSerializer(post).data, status=201)


class DraftView(APIView):
    @extend_schema(request=DraftSerializer, responses=PostSerializer)
    def put(self, request: Request, draft_id: uuid.UUID) -> Response:
        data = validated(DraftSerializer, request.data)
        draft = draft_from(data)
        post = services.save_draft(request.user, draft, draft_id=draft_id)
        return Response(PostSerializer(post).data)

    @extend_schema(responses={204: None})
    def delete(self, request: Request, draft_id: uuid.UUID) -> Response:
        services.discard_draft(request.user, draft_id)
        return Response(status=204)


def _required_key_of(request: Request) -> str:
    key = _key_of(request)
    if not key:
        message = f"The {_KEY_HEADER} header is required."
        raise ValidationFailed(message, fields={_KEY_HEADER: ["required"]})
    return key


def _key_of(request: Request) -> str:
    """Empty when the app sends none."""
    key = request.headers.get(_KEY_HEADER, "").strip()
    if len(key) > _KEY_MAX_LENGTH:
        message = f"The {_KEY_HEADER} header is over {_KEY_MAX_LENGTH} characters."
        raise ValidationFailed(message, fields={_KEY_HEADER: ["max_length"]})
    return key
