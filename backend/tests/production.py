"""Starting the production settings in a new process, as the server does."""

import os
import subprocess
import sys

READY = {
    "DJANGO_SECRET_KEY": "x" * 50,
    "FIELD_ENCRYPTION_KEYS": "y3JSXq4wUiWs86pDWq8a_1f5Ps1fQjp8avdYbsLkPss=",
    "DJANGO_ALLOWED_HOSTS": "api.pushit.app",
    "S3_ENDPOINT_URL": "https://0123456789abcdef.r2.cloudflarestorage.com",
    "S3_ACCESS_KEY_ID": "r2-key-id",
    "S3_SECRET_ACCESS_KEY": "r2-secret",
    "S3_BACKUP_BUCKET": "pushit-backups",
}
_SANDBOXES = ("BILLING_SANDBOX", "PLATFORMS_SANDBOX")


def start_production(**changes: str | None) -> subprocess.CompletedProcess[str]:
    """Imports config.settings.prod with every secret set and no sandbox, but
    for changes: a value replaces, None removes."""
    env = {k: v for k, v in os.environ.items() if k not in _SANDBOXES} | READY
    for name, value in changes.items():
        if value is None:
            env.pop(name, None)
        else:
            env[name] = value
    return subprocess.run(
        [sys.executable, "-c", "import config.settings.prod"],
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )
