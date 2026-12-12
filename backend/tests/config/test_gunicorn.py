"""gunicorn's settings for the API container (M4 of the demo check)."""

import importlib.util
from pathlib import Path
from types import SimpleNamespace

import pytest
from gunicorn.glogging import Logger

CONF = Path(__file__).resolve().parents[2] / "gunicorn.conf.py"


@pytest.fixture(scope="module")
def conf():
    spec = importlib.util.spec_from_file_location("gunicorn_conf", CONF)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def test_logs_one_line_per_request_to_the_console(conf) -> None:
    assert conf.accesslog == "-"
    assert "%(m)s" in conf.access_log_format
    assert "%(U)s" in conf.access_log_format
    assert "%(s)s" in conf.access_log_format


@pytest.mark.parametrize("atom", ["%(r)s", "%(q)s", "%(f)s", "%(a)s"])
def test_never_logs_the_query_string_or_the_visitor(conf, atom: str) -> None:
    """OAuth callbacks carry their code and state in the query string."""
    assert atom not in conf.access_log_format


def test_leaves_out_the_health_check(conf, monkeypatch) -> None:
    logged: list[str] = []
    monkeypatch.setattr(
        Logger, "access", lambda self, resp, req, environ, t: logged.append(req.path)
    )
    logger = object.__new__(conf.AccessLogger)

    for path in ["/api/v1/health", "/api/v1/posts", "/api/v1/accounts/callback"]:
        logger.access(None, SimpleNamespace(path=path), {}, None)

    assert logged == ["/api/v1/posts", "/api/v1/accounts/callback"]


def test_is_the_logger(conf) -> None:
    assert conf.logger_class is conf.AccessLogger
    assert (conf.bind, conf.workers) == ("0.0.0.0:8000", 3)


def test_masks_the_token_of_an_email_link(conf, monkeypatch) -> None:
    monkeypatch.setattr(
        Logger,
        "atoms",
        lambda self, resp, req, environ, t: {"U": "/reset-password/MTI/cz8-SECRET/"},
    )
    logger = object.__new__(conf.AccessLogger)

    assert logger.atoms(None, None, {}, None)["U"] == "/reset-password/…/"
