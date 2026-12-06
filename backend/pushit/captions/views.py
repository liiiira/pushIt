from drf_spectacular.utils import extend_schema
from rest_framework import serializers
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from pushit.captions.services import suggest
from pushit.core.choices import Platform


class SuggestRequestSerializer(serializers.Serializer):
    caption = serializers.CharField(allow_blank=True, trim_whitespace=False)
    platforms = serializers.ListField(
        child=serializers.ChoiceField(choices=Platform.choices)
    )


class SuggestionSerializer(serializers.Serializer):
    platform = serializers.ChoiceField(choices=Platform.choices)
    text = serializers.CharField()


class SuggestionsView(APIView):
    @extend_schema(
        operation_id="captions_suggestions",
        request=SuggestRequestSerializer,
        responses=SuggestionSerializer(many=True),
    )
    def post(self, request: Request) -> Response:
        data = SuggestRequestSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        suggestions = suggest(
            request.user,
            data.validated_data["caption"],
            [Platform(p) for p in data.validated_data["platforms"]],
        )
        return Response(SuggestionSerializer(suggestions, many=True).data)
