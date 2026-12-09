from drf_spectacular.utils import extend_schema
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework.views import APIView

from pushit.activity import services
from pushit.activity.serializers import (
    ActivityItemSerializer,
    DeviceSerializer,
    FeedbackSerializer,
    NotificationPreferencesSerializer,
)
from pushit.core.serializers import validated


class ActivityView(APIView):
    @extend_schema(responses=ActivityItemSerializer(many=True))
    def get(self, request: Request) -> Response:
        items = services.recent_activity(request.user)
        return Response(ActivityItemSerializer(items, many=True).data)


class NotificationPreferencesView(APIView):
    @extend_schema(responses=NotificationPreferencesSerializer)
    def get(self, request: Request) -> Response:
        preferences = services.preferences_of(request.user)
        return Response(NotificationPreferencesSerializer(preferences).data)

    @extend_schema(
        request=NotificationPreferencesSerializer,
        responses=NotificationPreferencesSerializer,
    )
    def put(self, request: Request) -> Response:
        data = validated(NotificationPreferencesSerializer, request.data)
        preferences = services.save_preferences(request.user, **data)
        return Response(NotificationPreferencesSerializer(preferences).data)


class FeedbackView(APIView):
    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "feedback"

    @extend_schema(request=FeedbackSerializer, responses={204: None})
    def post(self, request: Request) -> Response:
        data = validated(FeedbackSerializer, request.data)
        services.send_feedback(request.user, **data)
        return Response(status=204)


class DevicesView(APIView):
    @extend_schema(request=DeviceSerializer, responses={204: None})
    def post(self, request: Request) -> Response:
        data = validated(DeviceSerializer, request.data)
        services.register_device(request.user, data["fcm_token"])
        return Response(status=204)
