ARG FDB_VERSION=7.3.77
ARG RUST_VERSION=1.100.1

FROM debian:trixie-slim AS base
RUN apt-get update \
    && apt-get install -y --no-install-recommends bind9-dnsutils ca-certificates curl \
    && rm -rf /var/lib/apt/lists/*

# Extract the CLI and client library without installing backup tools or services.
FROM base AS client
ARG FDB_VERSION
ARG TARGETARCH
RUN case "${TARGETARCH}" in \
      amd64) arch=amd64 ;; \
      arm64) arch=aarch64 ;; \
      *) echo "Unsupported FoundationDB architecture: ${TARGETARCH}" >&2; exit 1 ;; \
    esac \
    && url="https://github.com/apple/foundationdb/releases/download/${FDB_VERSION}/foundationdb-clients_${FDB_VERSION}-1_${arch}.deb" \
    && curl -fsSL --retry 3 "$url" -o client.deb \
    && curl -fsSL --retry 3 "$url.sha256" -o client.sha256 \
    && echo "$(cut -c1-64 client.sha256)  client.deb" | sha256sum -c - \
    && dpkg-deb -x client.deb /fdb \
    && rm client.deb client.sha256

FROM rust:${RUST_VERSION}-slim-trixie AS builder
WORKDIR /app
RUN apt-get update \
    && apt-get install -y --no-install-recommends libclang-dev \
    && rm -rf /var/lib/apt/lists/*

COPY --from=client /fdb/usr/lib/libfdb_c.so /usr/lib/
COPY Cargo.toml Cargo.lock build.rs ./
COPY src ./src

ARG FDB_VERSION
ARG TARGETARCH
RUN --mount=type=cache,target=/usr/local/cargo/registry \
    --mount=type=cache,id=fdbexporter-${TARGETARCH},target=/app/target,sharing=locked \
    case "${FDB_VERSION}" in \
      7.1.*) feature=fdb-7_1 ;; \
      7.3.*) feature=fdb-7_3 ;; \
      7.4.*) feature=fdb-7_4 ;; \
      *) echo "Unsupported FDB_VERSION: ${FDB_VERSION}" >&2; exit 1 ;; \
    esac \
    && cargo build --locked --release --no-default-features --features "binary,$feature" \
    && cp target/release/fdbexporter /app/fdbexporter

FROM base AS runtime
WORKDIR /app
COPY --from=client /fdb/usr/bin/fdbcli /usr/bin/
COPY --from=client /fdb/usr/lib/libfdb_c.so /usr/lib/
COPY --from=builder /app/fdbexporter ./
COPY .github/docker/run.sh /app/docker_entrypoint.sh
RUN fdbcli --version && ./fdbexporter --version
ENTRYPOINT ["/app/docker_entrypoint.sh"]
