import datetime as dt
import uuid

from drf_spectacular.utils import extend_schema, inline_serializer
from rest_framework import serializers
from rest_framework.permissions import AllowAny
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from pushit.posts.selectors import get_post
from pushit.posts.serializers import PostSerializer
from pushit.publishing import services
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
