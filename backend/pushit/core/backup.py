"""Nightly database backups to object storage (docs/BACKEND.md §8).

pg_dump writes a custom-format dump of the whole database, which goes to
the backup bucket under backups/. Only the newest BACKUPS_KEPT stay. The
dumps are named after their UTC time, so sorting the keys sorts them by age.
"""

import os
import subprocess
import tempfile

from django.conf import settings
from django.db import connection
from django.utils import timezone

from pushit.core.storage import storage_client

PREFIX = "backups/"


def pg_environment() -> dict[str, str]:
    """libpq's variables for the default database, for pg_dump and pg_restore."""
    db = connection.settings_dict
    return os.environ | {
        "PGHOST": db["HOST"],
        "PGPORT": str(db["PORT"] or 5432),
        "PGUSER": db["USER"],
        "PGPASSWORD": db["PASSWORD"],
        "PGDATABASE": db["NAME"],
    }


def back_up_database() -> str:
    """Dumps the database to the backup bucket; returns the new dump's key."""
    key = f"{PREFIX}pushit-{timezone.now():%Y-%m-%dT%H%MZ}.dump"
    with tempfile.NamedTemporaryFile(suffix=".dump") as dump:
        # pg_dump from PATH: the image's postgresql-client, the server's version.
        command = ["pg_dump", "--format=custom", "--no-owner", "--no-privileges"]
        subprocess.run(  # noqa: S603 (fixed arguments, no shell)
            [*command, f"--file={dump.name}"],
            env=pg_environment(),
            check=True,
            capture_output=True,
        )
        storage_client().upload_file(dump.name, settings.S3_BACKUP_BUCKET, key)
    _forget_old_backups()
    return key


def _forget_old_backups() -> None:
    client = storage_client()
    listing = client.list_objects_v2(Bucket=settings.S3_BACKUP_BUCKET, Prefix=PREFIX)
    keys = sorted(item["Key"] for item in listing.get("Contents", []))
    for key in keys[: -settings.BACKUPS_KEPT]:
        client.delete_object(Bucket=settings.S3_BACKUP_BUCKET, Key=key)
