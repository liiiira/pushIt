from django.db import DatabaseError, connection
from django.http import HttpRequest, JsonResponse
from drf_spectacular.utils import extend_schema, inline_serializer
from rest_framework import serializers
from rest_framework.permissions import AllowAny
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from pushit.core.errors import error_body


def check_database() -> None:
    with connection.cursor() as cursor:
        cursor.execute("SELECT 1")


_HEALTH = inline_serializer(name="Health", fields={"status": serializers.CharField()})


class HealthView(APIView):
    """Liveness for the proxy and the deploy script: is the database reachable."""

    authentication_classes = ()
    permission_classes = (AllowAny,)

    @extend_schema(
        operation_id="health",
        responses={200: _HEALTH, 503: _HEALTH},
        auth=[],
    )
    def get(self, request: Request) -> Response:
        try:
            check_database()
        except DatabaseError:
            return Response({"status": "unavailable"}, status=503)
        return Response({"status": "ok"})


def not_found_view(request: HttpRequest, exception: Exception) -> JsonResponse:
    """handler404: paths outside DRF's views answer in the API's envelope too."""
    return JsonResponse(error_body("not_found", "Not found."), status=404)


def server_error_view(request: HttpRequest) -> JsonResponse:
    """handler500, for errors raised outside DRF's views."""
    return JsonResponse(error_body("server_error", "Server error."), status=500)
