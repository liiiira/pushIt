"""Starting the production settings in a new process, as the server does."""

import json
import os
import subprocess
import sys
from typing import Any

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
    for changes: a value replaces, None removes.

    The settings still read backend/.env, which fills in what None removed:
    give "" for a setting that must be missing (.env.example sets most).
    """
    return _run("import config.settings.prod", changes)


def production_settings(*names: str, **changes: str | None) -> dict[str, Any]:
    """The named settings production starts with, after changes as above."""
    code = (
        "import json, config.settings.prod as s; "
        f"print(json.dumps({{n: getattr(s, n, None) for n in {names!r}}}))"
    )
    result = _run(code, changes)
    assert result.returncode == 0, result.stderr
    return json.loads(result.stdout)


def start_demo(**changes: str | None) -> subprocess.CompletedProcess[str]:
    """Imports config.settings.demo, as start_production does prod."""
    return _run("import config.settings.demo", changes)


def demo_settings(*names: str, **changes: str | None) -> dict[str, Any]:
    """The named settings the demo server starts with."""
    code = (
        "import json, config.settings.demo as s; "
        f"print(json.dumps({{n: getattr(s, n, None) for n in {names!r}}}))"
    )
    result = _run(code, changes)
    assert result.returncode == 0, result.stderr
    return json.loads(result.stdout)


def _run(code: str, changes: dict[str, str | None]) -> subprocess.CompletedProcess[str]:
    env = {k: v for k, v in os.environ.items() if k not in _SANDBOXES} | READY
    for name, value in changes.items():
        if value is None:
            env.pop(name, None)
        else:
            env[name] = value
    return subprocess.run(  # noqa: S603 (the tests' own code, no shell)
        [sys.executable, "-c", code],
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )
