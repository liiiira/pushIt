from drf_spectacular.utils import extend_schema, inline_serializer
from rest_framework import serializers
from rest_framework.permissions import AllowAny
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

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
