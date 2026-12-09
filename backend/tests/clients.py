"""API clients for tests."""

from rest_framework.test import APIClient

from pushit.users.models import User


def signed_in(user: User) -> APIClient:
    """Acting as user, with no token round trip (force_authenticate)."""
    api = APIClient()
    api.force_authenticate(user)
    return api
