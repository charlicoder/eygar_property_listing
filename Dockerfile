# ---------- Builder stage ----------
FROM python:3.12-alpine3.18 AS builder

ENV PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PYTHONDONTWRITEBYTECODE=1

WORKDIR /build

RUN apk add --no-cache \
      build-base \
      libffi-dev \
      openssl-dev \
      postgresql-dev \
      musl-dev \
      linux-headers \
      ca-certificates \
      curl \
 && python -m pip install --upgrade pip setuptools wheel

COPY requirements.txt .
RUN pip wheel --no-deps --wheel-dir /wheels -r requirements.txt

COPY . /build/app


# ---------- Runtime stage ----------
FROM python:3.12-alpine3.18 AS runtime

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PATH="/opt/venv/bin:$PATH"

WORKDIR /app

RUN apk add --no-cache \
      postgresql-libs \
      libstdc++ \
      ca-certificates \
      tini \
      curl

ARG APP_USER=appuser
ARG APP_UID=1000
RUN addgroup -g ${APP_UID} ${APP_USER} \
 && adduser -D -u ${APP_UID} -G ${APP_USER} ${APP_USER}

COPY --from=builder /wheels /wheels
COPY --from=builder /build/app /app

RUN python -m venv /opt/venv \
 && /opt/venv/bin/pip install --upgrade pip \
 && /opt/venv/bin/pip install --no-index --find-links /wheels -r requirements.txt \
    || /opt/venv/bin/pip install --no-cache-dir -r requirements.txt \
 && rm -rf /wheels /root/.cache/pip

# Copy startup script
COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
RUN chmod +x /usr/local/bin/docker-entrypoint.sh

RUN chown -R ${APP_USER}:${APP_USER} /app
USER ${APP_USER}

EXPOSE 8001
STOPSIGNAL SIGTERM

HEALTHCHECK --interval=30s --timeout=5s --start-period=5s --retries=3 \
  CMD curl --fail --silent http://localhost:8001/health || exit 1

ENTRYPOINT ["/sbin/tini", "--", "/usr/local/bin/docker-entrypoint.sh"]

CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8001"]
