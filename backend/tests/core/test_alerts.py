import datetime as dt
import logging

import pytest
import time_machine
from django.core import mail

from pushit.core.alerts import alert_operators

T0 = dt.datetime(2026, 11, 12, 15, 48, tzinfo=dt.UTC)


@pytest.fixture(autouse=True)
def operators(settings) -> None:
    settings.ADMINS = [("Operator", "ops@example.com")]
    settings.EMAIL_BACKEND = "django.core.mail.backends.locmem.EmailBackend"


def test_mails_the_operators_and_logs(caplog) -> None:
    with caplog.at_level(logging.ERROR, logger="pushit.alerts"):
        alerted = alert_operators(
            "Late post", "p1 on youtube is 6 min late.", once_key="k"
        )

    assert alerted
    assert [message.to for message in mail.outbox] == [["ops@example.com"]]
    assert mail.outbox[0].subject.endswith("Late post")
    assert mail.outbox[0].body == "p1 on youtube is 6 min late."
    assert "Late post: p1 on youtube is 6 min late." in caplog.text


def test_alerts_once_a_day_per_key() -> None:
    with time_machine.travel(T0, tick=False):
        alert_operators("Late post", "first", once_key="late:t1")
        alert_operators("Late post", "again", once_key="late:t1")
        alert_operators("Late post", "another", once_key="late:t2")
    with time_machine.travel(T0 + dt.timedelta(hours=24, minutes=1), tick=False):
        alert_operators("Late post", "a day later", once_key="late:t1")

    assert [message.body for message in mail.outbox] == [
        "first",
        "another",
        "a day later",
    ]


def test_without_operators_it_still_logs(settings, caplog) -> None:
    settings.ADMINS = []

    with caplog.at_level(logging.ERROR, logger="pushit.alerts"):
        alert_operators("Late post", "nobody to mail", once_key="k2")

    assert mail.outbox == []
    assert "nobody to mail" in caplog.text
