# syntax=docker/dockerfile:1

ARG RUST_VERSION=bookworm
ARG NODE_VERSION=22

# ---------------------------------------------------------------------------
# Etapa 1: Base con Rust, Node.js, Git, socat y Laravel CLI
# ---------------------------------------------------------------------------
FROM rust:${RUST_VERSION} AS base

ENV CARGO_HOME=/usr/local/cargo \
    RUSTUP_HOME=/usr/local/rustup \
    PATH="/usr/local/cargo/bin:/root/.laravel/bin:${PATH}"

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    git \
    socat \
    build-essential \
    pkg-config \
    libssl-dev \
    libpq-dev \
    && rm -rf /var/lib/apt/lists/*

ARG NODE_VERSION
RUN curl -fsSL https://deb.nodesource.com/setup_${NODE_VERSION}.x | bash - \
    && apt-get install -y --no-install-recommends nodejs \
    && rm -rf /var/lib/apt/lists/*

RUN curl -fsSL https://laravel.com/install.sh | sh

WORKDIR /app

# ---------------------------------------------------------------------------
# Etapa 2: Desarrollo (puente 0.0.0.0:8000 -> 127.0.0.1:8000 + laravel dev)
# ---------------------------------------------------------------------------
FROM base AS dev

ENV APP_ENV=local \
    APP_DEBUG=true

EXPOSE 8000 5173

CMD ["bash", "-c", "socat TCP-LISTEN:8080,fork,bind=0.0.0.0 TCP:127.0.0.1:8000 & exec laravel dev"]

# ---------------------------------------------------------------------------
# Etapa 3: Compilación de assets frontend y binario Rust en release
# ---------------------------------------------------------------------------
FROM base AS builder

COPY package*.json ./
RUN npm ci

COPY . .

RUN if [ -f .cargo/config.toml ]; then \
    sed -i 's/{cargo-cache-home}/target/g' .cargo/config.toml; \
    fi

RUN npm run build && cargo build --release

# ---------------------------------------------------------------------------
# Etapa 4: Imagen final de producción (ligera)
# ---------------------------------------------------------------------------
FROM debian:bookworm-slim AS prod

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    libpq5 \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY --from=builder /app/target/release/app /usr/local/bin/laravel-app

ENV APP_ENV=production \
    APP_DEBUG=false \
    PORT=8000

EXPOSE 8000

CMD ["/usr/local/bin/laravel-app"]