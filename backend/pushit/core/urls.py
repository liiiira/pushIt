"""The health check a monitor polls."""

from django.urls import path

from pushit.core.views import HealthView

urlpatterns = [
    path("health", HealthView.as_view(), name="health"),
]
