from drf_spectacular.utils import extend_schema
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from pushit.billing import services
from pushit.billing.plans import ALL_PLANS
from pushit.billing.serializers import (
    PlanSerializer,
    PurchaseSerializer,
    ReferralSerializer,
    SubscriptionSerializer,
    UsageSerializer,
)


class PlansView(APIView):
    @extend_schema(responses=PlanSerializer(many=True))
    def get(self, request: Request) -> Response:
        return Response(PlanSerializer(ALL_PLANS, many=True).data)


class SubscriptionView(APIView):
    @extend_schema(responses=SubscriptionSerializer)
    def get(self, request: Request) -> Response:
        current = services.subscription_of(request.user)
        return Response(SubscriptionSerializer(current).data)


class UsageView(APIView):
    @extend_schema(responses=UsageSerializer)
    def get(self, request: Request) -> Response:
        return Response(UsageSerializer(services.usage_of(request.user)).data)


class PurchasesView(APIView):
    @extend_schema(request=PurchaseSerializer, responses={201: SubscriptionSerializer})
    def post(self, request: Request) -> Response:
        data = PurchaseSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        current = services.record_purchase(request.user, **data.validated_data)
        return Response(SubscriptionSerializer(current).data, status=201)


class ReferralView(APIView):
    @extend_schema(responses=ReferralSerializer)
    def get(self, request: Request) -> Response:
        return Response(ReferralSerializer(services.referral_of(request.user)).data)
