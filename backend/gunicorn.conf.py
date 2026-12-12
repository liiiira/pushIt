"""gunicorn's settings for the API container (docs/BACKEND.md §8). gunicorn
reads this file from its working directory, /app."""

from gunicorn.glogging import Logger

bind = "0.0.0.0:8000"
workers = 3

# One line per request, so a session can be followed in the logs (M4 of the
# demo check). %(U)s is the path alone: OAuth callbacks carry their code and
# state in the query string, which stays out, as do the visitor's address
# and browser.
accesslog = "-"
access_log_format = "%(m)s %(U)s %(s)s %(B)s %(M)sms"

HEALTH_PATH = "/api/v1/health"


class AccessLogger(Logger):
    """Leaves out the container's health check, which runs every 5 s."""

    def access(self, resp, req, environ, request_time) -> None:
        if req.path != HEALTH_PATH:
            super().access(resp, req, environ, request_time)


logger_class = AccessLogger
