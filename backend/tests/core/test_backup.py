import datetime as dt
import os
import subprocess
import sys
import uuid
from collections.abc import Iterator
from pathlib import Path

import psycopg
import pytest
import time_machine
from celery.schedules import crontab
from django.conf import settings as django_settings
from django.db import connection

from pushit.core.backup import back_up_database, pg_environment
from pushit.core.storage import storage_client
from pushit.core.tasks import back_up_database as back_up_task
from pushit.users.models import User

BUCKET = "pushit-test-backups"

pytestmark = pytest.mark.django_db(transaction=True)


@pytest.fixture(autouse=True)
def backup_bucket(settings) -> Iterator[None]:
    settings.S3_BACKUP_BUCKET = BUCKET
    client = storage_client()
    client.create_bucket(Bucket=BUCKET)
    yield
    for item in client.list_objects_v2(Bucket=BUCKET).get("Contents", []):
        client.delete_object(Bucket=BUCKET, Key=item["Key"])
    client.delete_bucket(Bucket=BUCKET)


def stored_keys() -> list[str]:
    listing = storage_client().list_objects_v2(Bucket=BUCKET)
    return sorted(item["Key"] for item in listing.get("Contents", []))


@pytest.fixture
def scratch_database() -> Iterator[str]:
    """An empty database to restore into, dropped afterwards."""
    name = f"pushit_restore_{uuid.uuid4().hex[:8]}"
    db = connection.settings_dict
    params = {
        "host": db["HOST"],
        "port": db["PORT"] or 5432,
        "user": db["USER"],
        "password": db["PASSWORD"],
        "dbname": "postgres",
        "autocommit": True,
    }
    with psycopg.connect(**params) as admin:
        admin.execute(f'CREATE DATABASE "{name}"')
    yield name
    with psycopg.connect(**params) as admin:
        admin.execute(f'DROP DATABASE "{name}" WITH (FORCE)')


def test_a_backup_restores_the_database(tmp_path: Path, scratch_database) -> None:
    User.objects.create_user(
        email="kept@example.com", name="Kept", password="correct-horse-2"
    )

    key = back_up_database()

    dump = tmp_path / "pushit.dump"
    storage_client().download_file(BUCKET, key, str(dump))
    env = pg_environment() | {"PGDATABASE": scratch_database}
    command = ["pg_restore", "--no-owner", "--no-privileges", "--dbname"]
    subprocess.run(  # noqa: S603 (fixed arguments, no shell)
        [*command, scratch_database, str(dump)],
        env=env,
        check=True,
        capture_output=True,
    )
    with psycopg.connect(
        host=env["PGHOST"],
        port=env["PGPORT"],
        user=env["PGUSER"],
        password=env["PGPASSWORD"],
        dbname=scratch_database,
    ) as restored:
        emails = [
            row[0]
            for row in restored.execute(
                f"SELECT email FROM {User._meta.db_table}"  # noqa: S608
            )
        ]
    assert emails == ["kept@example.com"]


def test_a_backup_is_named_after_its_time() -> None:
    with time_machine.travel(dt.datetime(2026, 11, 12, 3, 0, tzinfo=dt.UTC)):
        key = back_up_database()

    assert key == "backups/pushit-2026-11-12T0300Z.dump"
    assert stored_keys() == [key]


def test_only_the_newest_backups_stay(settings) -> None:
    settings.BACKUPS_KEPT = 2
    for day in ("01", "02", "03"):
        storage_client().put_object(
            Bucket=BUCKET, Key=f"backups/pushit-2026-11-{day}T0300Z.dump", Body=b"old"
        )

    with time_machine.travel(dt.datetime(2026, 11, 12, 3, 0, tzinfo=dt.UTC)):
        back_up_database()

    assert stored_keys() == [
        "backups/pushit-2026-11-03T0300Z.dump",
        "backups/pushit-2026-11-12T0300Z.dump",
    ]


def test_without_a_backup_bucket_nothing_runs(settings) -> None:
    settings.S3_BACKUP_BUCKET = ""

    assert back_up_task() is None
    assert stored_keys() == []


def test_the_task_backs_up() -> None:
    back_up_task()

    assert len(stored_keys()) == 1


def test_production_needs_a_backup_bucket() -> None:
    env = os.environ | {
        "DJANGO_SECRET_KEY": "x" * 50,
        "FIELD_ENCRYPTION_KEYS": "y3JSXq4wUiWs86pDWq8a_1f5Ps1fQjp8avdYbsLkPss=",
        "DJANGO_ALLOWED_HOSTS": "api.pushit.app",
        "S3_BACKUP_BUCKET": "",
    }
    result = subprocess.run(
        [sys.executable, "-c", "import config.settings.prod"],
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )

    assert "S3_BACKUP_BUCKET" in result.stderr


def test_runs_every_night() -> None:
    entry = django_settings.CELERY_BEAT_SCHEDULE["core-back-up-database"]

    assert entry["task"] == back_up_task.name
    assert entry["schedule"] == crontab(hour=3, minute=0)
