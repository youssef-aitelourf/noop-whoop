FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1

WORKDIR /app

# Dedicated UID/GID 10001 (never collides with the host's own users)
RUN groupadd -g 10001 noop && useradd -u 10001 -g 10001 -M -s /usr/sbin/nologin noop

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# The code stays owned by root: the server cannot change it. Only /data is writable.
COPY app ./app
RUN mkdir -p /data && chown noop:noop /data

# Set by deploy.sh and shown by /health. Last, so that a new commit does not rebuild what is above.
ARG NOOP_VERSION=dev
ENV NOOP_VERSION=$NOOP_VERSION

USER 10001:10001

EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=3)"

# No access log: the address of a food search holds what was typed.
CMD ["uvicorn", "app.main:create_app", "--factory", "--host", "0.0.0.0", "--port", "8000", "--workers", "1", "--no-server-header", "--no-access-log"]
