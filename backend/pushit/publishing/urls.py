from django.urls import path

from pushit.publishing.views import PublishingHealthView

urlpatterns = [
    path("health/publishing", PublishingHealthView.as_view(), name="health-publishing"),
]
