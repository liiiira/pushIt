FROM docker.io/library/python:3.13-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    UV_COMPILE_BYTECODE=1 \
    UV_LINK_MODE=copy \
    UV_PROJECT_ENVIRONMENT=/opt/venv \
    PATH="/opt/venv/bin:$PATH"

# ffprobe (from ffmpeg) reads the duration and size of uploaded videos, and ffmpeg
# cuts their cover frames;
# pg_dump (postgresql-client, 17 on Debian 13 like the server) backs up the database.
RUN apt-get update \
    && apt-get install -y --no-install-recommends ffmpeg postgresql-client \
    && rm -rf /var/lib/apt/lists/*

COPY --from=ghcr.io/astral-sh/uv:0.13.12 /uv /uvx /bin/

WORKDIR /app
COPY pyproject.toml uv.lock .python-version ./
RUN uv sync --frozen --no-dev --no-install-project

COPY . .
# staticfiles exists and belongs to app, so the volume mounted there does too.
RUN useradd --create-home app && mkdir -p staticfiles && chown -R app /app
USER app

EXPOSE 8000
# Settings in gunicorn.conf.py (bind, workers, access log).
CMD ["gunicorn", "config.wsgi:application"]
