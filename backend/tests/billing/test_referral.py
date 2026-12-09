import datetime as dt
import re
from typing import Any

import pytest
import time_machine
from django.core import mail
from django.test import Client
from rest_framework.test import APIClient

from pushit.billing import services
from pushit.billing.choices import BillingPeriod, PlanTier
from pushit.billing.models import Referral, ReferralCode, Subscription
from pushit.billing.services import (
    code_for,
    join_with_code,
    record_purchase,
    subscription_of,
)
from pushit.users import google
from pushit.users.models import User
from pushit.users.services import mark_email_verified
from tests.clients import signed_in
from tests.contract import assert_shape
from tests.users.factories import UserFactory

# 14:48 UTC: the same day in Algiers (UTC+1), the creators' time zone.
NOW = dt.datetime(2026, 11, 12, 14, 48, tzinfo=dt.UTC)
TODAY = dt.date(2026, 11, 12)
CODE = re.compile(r"^[A-Z]{2,4}-[A-HJ-NP-Z2-9]{4}$")
LINK = re.compile(r"https?://\S+/verify-email/\S+")

pytestmark = [pytest.mark.django_db, pytest.mark.usefixtures("frozen")]


@pytest.fixture
def lyes() -> User:
    return UserFactory(name="Lyes", time_zone="Africa/Algiers")


def register(email: str = "sara@example.com", **extra: str) -> User:
    response = APIClient().post(
        "/api/v1/auth/register",
        {
            "name": "Sara",
            "email": email,
            "password": "correct horse",
            "time_zone": "Africa/Algiers",
        }
        | extra,
        format="json",
    )
    assert response.status_code == 201, response.json()
    return User.objects.get(email=email)


def open_verification_link(user: User) -> None:
    message = next(m for m in reversed(mail.outbox) if user.email in m.to)
    url = LINK.search(message.body).group(0)
    assert Client().get("/" + url.split("/", 3)[3]).status_code == 200


def credit_of(user: User) -> tuple[str, str | None, dt.date | None]:
    current = subscription_of(user)
    return (current.plan.tier, current.period, current.renews_on)


ONE_MONTH = ("pro", None, TODAY + dt.timedelta(days=30))


class TestCode:
    def test_every_creator_has_one_code_from_their_name(self, lyes) -> None:
        response = signed_in(lyes).get("/api/v1/referral")

        assert response.status_code == 200
        assert_shape(response.json(), "billing_referral.json")
        code = response.json()["code"]
        assert CODE.match(code), code
        assert code.startswith("LYES-")
        assert signed_in(lyes).get("/api/v1/referral").json()["code"] == code
        assert response.json() | {"code": "-"} == {
            "code": "-",
            "joined_count": 0,
            "months_earned": 0,
        }

    def test_a_code_someone_has_is_not_given_again(
        self, lyes, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        ReferralCode.objects.create(user=UserFactory(), code="LYES-AAAA")
        letters = iter("AAAABBBB")
        monkeypatch.setattr(services.secrets, "choice", lambda _: next(letters))

        assert code_for(lyes) == "LYES-BBBB"

    def test_with_no_free_code_left_it_gives_up(
        self, lyes, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        ReferralCode.objects.create(user=UserFactory(), code="LYES-AAAA")
        monkeypatch.setattr(services.secrets, "choice", lambda _: "A")

        with pytest.raises(RuntimeError):
            code_for(lyes)

    def test_a_code_a_parallel_request_just_made_is_kept(
        self, lyes, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        """It made the code after this request looked for one."""
        ReferralCode.objects.create(user=lyes, code="LYES-ZZZZ")
        real = services._code_of
        looks = []

        def not_there_at_first(user: User) -> str | None:
            looks.append(user)
            return None if len(looks) == 1 else real(user)

        monkeypatch.setattr(services, "_code_of", not_there_at_first)

        assert code_for(lyes) == "LYES-ZZZZ"

    @pytest.mark.parametrize(
        ("name", "prefix"),
        [("Élodie Martin", "ELOD-"), ("Al", "AL-"), ("李明", "PUSH-"), ("", "PUSH-")],
    )
    def test_a_name_without_enough_latin_letters_falls_back(self, name, prefix) -> None:
        assert code_for(UserFactory(name=name)).startswith(prefix)

    def test_needs_a_signed_in_user(self) -> None:
        assert APIClient().get("/api/v1/referral").status_code == 401


class TestJoining:
    def test_the_month_is_credited_to_both_when_the_email_is_verified(
        self, lyes
    ) -> None:
        sara = register(referral_code=f"  {code_for(lyes).lower()} ")

        assert credit_of(sara) == ("free", None, None)
        assert credit_of(lyes) == ("free", None, None)

        open_verification_link(sara)

        assert credit_of(sara) == ONE_MONTH
        assert credit_of(lyes) == ONE_MONTH
        body = signed_in(lyes).get("/api/v1/referral").json()
        assert (body["joined_count"], body["months_earned"]) == (1, 1)
        subscription = signed_in(sara).get("/api/v1/subscription").json()
        assert (subscription["plan"]["tier"], subscription["period"]) == ("pro", None)
        assert subscription["renews_on"] == "2026-12-12"

    def test_verifying_twice_credits_once(self, lyes) -> None:
        sara = register(referral_code=code_for(lyes))
        open_verification_link(sara)

        sara.is_email_verified = False
        sara.save(update_fields=["is_email_verified"])
        mark_email_verified(sara)

        assert credit_of(lyes) == ONE_MONTH
        assert signed_in(lyes).get("/api/v1/referral").json()["months_earned"] == 1

    def test_an_unknown_code_is_ignored(self) -> None:
        sara = register(referral_code="NOPE-2222")

        open_verification_link(sara)

        assert not Referral.objects.exists()
        assert credit_of(sara) == ("free", None, None)

    def test_without_a_code_nothing_is_credited(self, lyes) -> None:
        open_verification_link(register())

        assert not Referral.objects.exists()

    def test_a_creator_cannot_use_their_own_code(self, lyes) -> None:
        join_with_code(lyes, code_for(lyes))

        assert not Referral.objects.exists()

    def test_a_creator_joins_with_one_code_only(self, lyes) -> None:
        sara = register(referral_code=code_for(lyes))

        join_with_code(sara, code_for(UserFactory(name="Nadia")))

        assert Referral.objects.get(invitee=sara).inviter == lyes

    def test_the_invitee_is_credited_even_if_the_inviter_left(self, lyes) -> None:
        sara = register(referral_code=code_for(lyes))
        lyes.delete()

        open_verification_link(sara)

        assert credit_of(sara) == ONE_MONTH

    def test_each_verified_invitee_adds_a_month(self, lyes) -> None:
        open_verification_link(
            register("sara@example.com", referral_code=code_for(lyes))
        )
        open_verification_link(
            register("nadia@example.com", referral_code=code_for(lyes))
        )

        assert credit_of(lyes) == ("pro", None, TODAY + dt.timedelta(days=60))
        body = signed_in(lyes).get("/api/v1/referral").json()
        assert (body["joined_count"], body["months_earned"]) == (2, 2)


class TestGoogle:
    @pytest.fixture(autouse=True)
    def _google(self, monkeypatch: pytest.MonkeyPatch) -> None:
        monkeypatch.setattr(
            google, "verify", lambda token: google.GoogleIdentity(token, "Sara")
        )

    def sign_in(self, email: str, **extra: str) -> None:
        response = APIClient().post(
            "/api/v1/auth/google",
            {"id_token": email, "time_zone": "Africa/Algiers"} | extra,
            format="json",
        )
        assert response.status_code == 200, response.json()

    def test_a_first_google_sign_in_with_a_code_is_credited_at_once(self, lyes) -> None:
        self.sign_in("sara@example.com", referral_code=code_for(lyes))

        assert credit_of(User.objects.get(email="sara@example.com")) == ONE_MONTH
        assert credit_of(lyes) == ONE_MONTH

    def test_a_later_google_sign_in_does_not_join(self, lyes) -> None:
        UserFactory(email="sara@example.com", is_email_verified=True)

        self.sign_in("sara@example.com", referral_code=code_for(lyes))

        assert not Referral.objects.exists()

    def test_google_verifying_a_registered_account_credits_it(self, lyes) -> None:
        sara = register(referral_code=code_for(lyes))

        self.sign_in(sara.email)

        assert credit_of(sara) == ONE_MONTH
        assert credit_of(lyes) == ONE_MONTH


class TestPrecedence:
    def credit(self, user: User) -> None:
        sara = register(referral_code=code_for(user))
        open_verification_link(sara)

    def test_a_paid_plan_takes_precedence_over_a_credit(self, lyes) -> None:
        Subscription.objects.create(
            user=lyes,
            tier=PlanTier.STUDIO,
            period=BillingPeriod.MONTHLY,
            renews_on=TODAY + dt.timedelta(days=5),
        )
        self.credit(lyes)

        assert credit_of(lyes) == ("studio", "monthly", TODAY + dt.timedelta(days=5))

    def test_the_credit_counts_once_the_paid_plan_lapses(self, lyes) -> None:
        Subscription.objects.create(
            user=lyes, tier=PlanTier.PRO, period=BillingPeriod.MONTHLY, renews_on=TODAY
        )
        self.credit(lyes)

        with time_machine.travel(NOW + dt.timedelta(days=10), tick=False):
            assert credit_of(lyes) == ONE_MONTH

    def test_the_credit_ends_on_its_day(self, lyes) -> None:
        self.credit(lyes)

        with time_machine.travel(NOW + dt.timedelta(days=29), tick=False):
            assert credit_of(lyes) == ONE_MONTH
        with time_machine.travel(NOW + dt.timedelta(days=30), tick=False):
            assert credit_of(lyes) == ("free", None, None)

    def test_a_purchase_keeps_the_credit(self, lyes, settings: Any) -> None:
        settings.BILLING_SANDBOX = True
        self.credit(lyes)

        record_purchase(lyes, "pushit_studio_monthly", "sandbox-1")

        assert Subscription.objects.get(
            user=lyes
        ).credit_ends_on == TODAY + dt.timedelta(days=30)
