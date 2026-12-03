FROM ghcr.io/astral-sh/uv:0.13.0 AS uv

FROM python:3.14-slim AS builder
COPY --from=uv /uv /uvx /usr/local/bin/
ENV UV_COMPILE_BYTECODE=1 UV_LINK_MODE=copy
WORKDIR /app
COPY pyproject.toml uv.lock ./
RUN uv sync --locked --no-dev --no-install-project

FROM python:3.14-slim AS runtime-base
ENV PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1 PATH="/app/.venv/bin:$PATH"
RUN groupadd --gid 10001 app && useradd --uid 10001 --gid app --no-create-home app
WORKDIR /app
COPY --from=builder /app/.venv /app/.venv

# Long-running workers are separate build targets so Kubernetes can deploy and
# scale them independently from the HTTP API.
FROM runtime-base AS event-publisher
COPY src ./src
USER app
CMD ["python", "-m", "src.learning_events.worker", "publisher"]

FROM runtime-base AS notification-worker
COPY src ./src
USER app
CMD ["python", "-m", "src.learning_events.worker", "consumer"]

# Run this target as a Kubernetes Job before rolling out application pods.
FROM runtime-base AS migrations
COPY src ./src
COPY migrations ./migrations
COPY alembic.ini ./
USER app
CMD ["alembic", "upgrade", "head"]

# Keep the API as the final target so `docker build .` remains backwards
# compatible and still produces the web application image.
FROM runtime-base AS api
COPY src ./src
COPY bin ./bin
COPY migrations ./migrations
COPY alembic.ini ./
USER app
EXPOSE 8000
HEALTHCHECK --interval=15s --timeout=5s --start-period=10s --retries=3 \
    CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health/live', timeout=3)"
CMD ["uvicorn", "src.app:app", "--host", "0.0.0.0", "--port", "8000"]
