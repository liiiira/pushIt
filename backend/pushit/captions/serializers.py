"""Shapes of the captions endpoint (docs/API.md §4.7)."""

from rest_framework import serializers

from pushit.core.choices import Platform
from pushit.core.serializers import EnumField


class SuggestRequestSerializer(serializers.Serializer):
    caption = serializers.CharField(allow_blank=True, trim_whitespace=False)
    platforms = serializers.ListField(child=EnumField(Platform))


class SuggestionSerializer(serializers.Serializer):
    platform = serializers.ChoiceField(choices=Platform.choices)
    text = serializers.CharField()
