from django.db import DatabaseError, connection
from rest_framework.permissions import AllowAny
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView


def check_database() -> None:
    with connection.cursor() as cursor:
        cursor.execute("SELECT 1")


class HealthView(APIView):
    """Liveness for the proxy and the deploy script: is the database reachable."""

    authentication_classes = ()
    permission_classes = (AllowAny,)

    def get(self, request: Request) -> Response:
        try:
            check_database()
        except DatabaseError:
            return Response({"status": "unavailable"}, status=503)
        return Response({"status": "ok"})
