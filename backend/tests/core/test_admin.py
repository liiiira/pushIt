"""Every model can be looked at in the admin, by a readable name."""

import pytest
from django.apps import apps
from django.contrib import admin
from django.db import models
from django.test import Client
from django.urls import reverse

from tests.users.factories import UserFactory

PUSHIT_MODELS = [m for m in apps.get_models() if m.__module__.startswith("pushit.")]


@pytest.mark.parametrize("model", PUSHIT_MODELS, ids=lambda m: m.__name__)
def test_every_model_is_in_the_admin(model: type[models.Model]) -> None:
    assert admin.site.is_registered(model)


@pytest.mark.parametrize("model", PUSHIT_MODELS, ids=lambda m: m.__name__)
def test_every_model_has_its_own_name(model: type[models.Model]) -> None:
    assert model.__str__ is not models.Model.__str__


@pytest.fixture
def team() -> Client:
    """Someone who runs pushIt, in the admin."""
    browser = Client()
    browser.force_login(UserFactory(is_staff=True, is_superuser=True))
    return browser


@pytest.mark.django_db
@pytest.mark.parametrize("model", PUSHIT_MODELS, ids=lambda m: m.__name__)
def test_every_model_s_list_opens(team: Client, model: type[models.Model]) -> None:
    meta = model._meta
    url = reverse(f"admin:{meta.app_label}_{meta.model_name}_changelist")

    assert team.get(url, {"q": "x"}).status_code == 200
