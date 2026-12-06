import datetime as dt
import uuid

from drf_spectacular.utils import extend_schema, inline_serializer
from rest_framework import serializers
from rest_framework.permissions import AllowAny
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from pushit.core.choices import Platform
from pushit.platforms.choices import DeleteMethod
from pushit.posts.selectors import get_post
from pushit.posts.serializers import PostSerializer
from pushit.publishing import deletion, services, tasks
from pushit.publishing.choices import DeletionOutcome, EditOutcome
from pushit.publishing.editing import edit_everywhere
from pushit.publishing.services import late_targets

_LATE = inline_serializer(
    name="PublishingHealth", fields={"late": serializers.IntegerField()}
)


class PublishingHealthView(APIView):
    """For an outside uptime monitor (docs/BACKEND.md §8): 503 while a post
    is late (spec R4). It sees what the workers' own alert cannot: beat or
    every worker being down."""

    authentication_classes = ()
    permission_classes = (AllowAny,)

    @extend_schema(
        operation_id="health_publishing",
        responses={200: _LATE, 503: _LATE},
        auth=[],
    )
    def get(self, request: Request) -> Response:
        late = late_targets().count()
        return Response({"late": late}, status=503 if late else 200)


class SnoozeSerializer(serializers.Serializer):
    delay_ms = serializers.IntegerField(min_value=1)


class TargetRetryView(APIView):
    @extend_schema(request=None, responses=PostSerializer)
    def post(self, request: Request, post_id: uuid.UUID, platform: str) -> Response:
        services.retry(request.user, post_id, platform)
        return Response(PostSerializer(get_post(request.user, post_id)).data)


class TargetConfirmView(APIView):
    @extend_schema(request=None, responses={204: None})
    def post(self, request: Request, post_id: uuid.UUID, platform: str) -> Response:
        services.confirm(request.user, post_id, platform)
        return Response(status=204)


class TargetSnoozeView(APIView):
    @extend_schema(request=SnoozeSerializer, responses={204: None})
    def post(self, request: Request, post_id: uuid.UUID, platform: str) -> Response:
        data = SnoozeSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        delay = dt.timedelta(milliseconds=data.validated_data["delay_ms"])
        services.snooze(request.user, post_id, platform, delay)
        return Response(status=204)


class EditSerializer(serializers.Serializer):
    """Title (YouTube) and caption; at least one."""

    title = serializers.CharField(
        required=False, allow_null=True, allow_blank=True, trim_whitespace=False
    )
    caption = serializers.CharField(
        required=False, allow_null=True, allow_blank=True, trim_whitespace=False
    )

    def validate(self, attrs: dict) -> dict:
        if attrs.get("title") is None and attrs.get("caption") is None:
            message = "Give a title, a caption or both."
            raise serializers.ValidationError(message, code="required")
        return attrs


class EditResultSerializer(serializers.Serializer):
    platform = serializers.ChoiceField(choices=Platform.choices)
    outcome = serializers.ChoiceField(choices=EditOutcome.choices)


class PostEditView(APIView):
    @extend_schema(
        operation_id="posts_edit",
        request=EditSerializer,
        responses=EditResultSerializer(many=True),
    )
    def post(self, request: Request, post_id: uuid.UUID) -> Response:
        data = EditSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        results = edit_everywhere(
            request.user,
            post_id,
            title=data.validated_data.get("title"),
            caption=data.validated_data.get("caption"),
        )
        return Response(EditResultSerializer(results, many=True).data)


class DeletionStepSerializer(serializers.Serializer):
    platform = serializers.ChoiceField(choices=Platform.choices)
    method = serializers.ChoiceField(choices=DeleteMethod.choices)
    outcome = serializers.ChoiceField(choices=DeletionOutcome.choices)


class PostDeletionView(APIView):
    @extend_schema(
        operation_id="posts_deletion_start",
        request=None,
        responses={202: DeletionStepSerializer(many=True)},
    )
    def post(self, request: Request, post_id: uuid.UUID) -> Response:
        steps = deletion.start_deletion(
            request.user, post_id, queue=tasks.queue_deletion_step
        )
        return Response(DeletionStepSerializer(steps, many=True).data, status=202)

    @extend_schema(
        operation_id="posts_deletion", responses=DeletionStepSerializer(many=True)
    )
    def get(self, request: Request, post_id: uuid.UUID) -> Response:
        steps = deletion.steps_of(request.user, post_id)
        return Response(DeletionStepSerializer(steps, many=True).data)
