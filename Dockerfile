# syntax=docker/dockerfile:1.7

# Build the browser engine (SIMD, scalar and threaded modules).
FROM rust:1-bookworm AS wasm
ENV PATH="/root/.cargo/bin:${PATH}"
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl git \
    && rm -rf /var/lib/apt/lists/*
RUN rustup target add wasm32-unknown-unknown \
    && curl -sSf https://rustwasm.github.io/wasm-pack/installer/init.sh | sh
WORKDIR /src
COPY Cargo.toml Cargo.lock ./
COPY crates ./crates
COPY apps/server ./apps/server
COPY scripts ./scripts
RUN mkdir -p apps/web/src/wasm
RUN --mount=type=cache,id=wasm-cargo-registry,target=/usr/local/cargo/registry \
    --mount=type=cache,id=wasm-cargo-git,target=/usr/local/cargo/git \
    --mount=type=cache,id=wasm-pack-cache,target=/root/.cache/.wasm-pack \
    --mount=type=cache,id=wasm-target,target=/src/target \
    scripts/build-wasm.sh
RUN rustup toolchain install nightly-2025-11-15 --profile minimal -c rust-src -t wasm32-unknown-unknown
RUN --mount=type=cache,id=wasm-cargo-registry,target=/usr/local/cargo/registry \
    --mount=type=cache,id=wasm-cargo-git,target=/usr/local/cargo/git \
    --mount=type=cache,id=wasm-pack-cache,target=/root/.cache/.wasm-pack \
    --mount=type=cache,id=wasm-target,target=/src/target \
    scripts/build-wasm-threads.sh

# Build the native simulation server.
FROM rust:1-bookworm AS server
RUN apt-get update \
    && apt-get install -y --no-install-recommends build-essential ca-certificates pkg-config \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY Cargo.toml Cargo.lock ./
COPY crates ./crates
COPY apps/server ./apps/server
RUN --mount=type=cache,id=server-cargo-registry,target=/usr/local/cargo/registry \
    --mount=type=cache,id=server-cargo-git,target=/usr/local/cargo/git \
    --mount=type=cache,id=server-target,target=/src/target \
    cargo build --release --locked --bin simulation-rs \
    && mkdir -p /out \
    && cp /src/target/release/simulation-rs /out/simulation-rs

# Build the web client. The image serves the page and the simulation API from
# one origin, so the client uses the native backend without a CORS setup.
FROM node:24-bookworm-slim AS web
ARG VITE_THB_API=same-origin
ENV VITE_THB_API=${VITE_THB_API}
RUN corepack enable && corepack prepare pnpm@10 --activate
WORKDIR /src
COPY apps/web ./apps/web
COPY --from=wasm /src/apps/web/src/wasm ./apps/web/src/wasm
RUN --mount=type=cache,target=/root/.local/share/pnpm/store \
    cd apps/web && pnpm install --frozen-lockfile
RUN cd apps/web && pnpm run build

# Final image: the Rust server serves the built client and the API on one
# port. Put your own reverse proxy in front of it.
FROM debian:bookworm-slim
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates libgcc-s1 tini \
    && rm -rf /var/lib/apt/lists/*
COPY --from=server /out/simulation-rs /usr/local/bin/simulation-rs
COPY --from=web /src/apps/web/dist /usr/share/thehumanbox/web

ENV THB_PROFILE=local \
    THB_SANDBOX=1 \
    BIND_HOST=0.0.0.0 \
    PORT=8000 \
    THB_WEB_DIR=/usr/share/thehumanbox/web
WORKDIR /data
VOLUME /data
EXPOSE 8000
ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["/usr/local/bin/simulation-rs"]
