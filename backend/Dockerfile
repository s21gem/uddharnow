# UddharNow API image.
# Build from the repository root:  docker compose -f deploy/docker-compose.yml build
FROM python:3.13-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    UDDHARNOW_DATA_DIR=/data \
    UDDHARNOW_HOST=0.0.0.0 \
    UDDHARNOW_PORT=8000

WORKDIR /app
COPY requirements-mid.txt .
RUN pip install --no-cache-dir -r requirements-mid.txt

# Code and seed data only; tests, tools and local data stay out (see .dockerignore).
COPY . .

# Runs as an unprivileged user; /data is the persistent volume.
RUN useradd --create-home uddhar && mkdir -p /data && chown uddhar /data
USER uddhar

EXPOSE 8000
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s \
  CMD python -c "import urllib.request; urllib.request.urlopen('http://localhost:8000/api/v1/health', timeout=4)"
CMD ["python", "main.py", "--api"]
