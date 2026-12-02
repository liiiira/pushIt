from pathlib import Path

from django.core.management import call_command

COMMITTED = Path(__file__).resolve().parent.parent / "openapi.yaml"
REGENERATE = "uv run python manage.py spectacular --file openapi.yaml --validate"


def test_committed_schema_matches_the_code(tmp_path: Path) -> None:
    generated = tmp_path / "openapi.yaml"

    call_command(
        "spectacular", "--file", str(generated), "--validate", "--fail-on-warn"
    )

    assert COMMITTED.exists(), f"Missing openapi.yaml. Run: {REGENERATE}"
    assert generated.read_text() == COMMITTED.read_text(), (
        f"openapi.yaml is stale. Run: {REGENERATE}"
    )
