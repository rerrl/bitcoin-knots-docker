# CONVOY DATUM Gateway — optional mining gateway for the Bitcoin Knots node.
#
# Built from a pinned git tag of https://github.com/CONVOYMining/datum_gateway so
# the image records exactly what it runs. To bump, change DATUM_VERSION and
# DATUM_COMMIT below together (see the README section "Mining (DATUM Gateway)").
FROM debian:bookworm-slim AS builder

# Pinned gateway release tag and the commit it must resolve to. The build fails
# if the tag resolves to anything else, so a moved tag cannot slip in silently.
ENV DATUM_VERSION=v0.5.0beta
ENV DATUM_COMMIT=69c61a95cb941c35138c30b8d738e789ad8cdac1
ENV DATUM_URL=https://github.com/CONVOYMining/datum_gateway

# Build dependencies (same set as upstream's Dockerfile). ca-certificates is
# required for the HTTPS git clone below; --no-install-recommends omits it.
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    build-essential \
    cmake \
    gcc \
    pkg-config \
    git \
    libjansson-dev \
    libmicrohttpd-dev \
    libsodium-dev \
    libcurl4-openssl-dev \
    && rm -rf /var/lib/apt/lists/*

# Clone the pinned tag and verify that it resolves to the expected commit. The
# gateway embeds its web dashboard assets into the binary at compile time, so
# nothing from www/ is needed in the runtime image.
RUN git clone $DATUM_URL /build \
 && cd /build \
 && git checkout $DATUM_VERSION \
 && head=$(git rev-parse HEAD) \
 && echo "datum_gateway $DATUM_VERSION -> $head" \
 && if [ "$head" != "$DATUM_COMMIT" ]; then \
        echo "ERROR: $DATUM_VERSION resolved to $head, expected $DATUM_COMMIT" >&2; \
        exit 1; \
    fi \
 && echo "$head" > /datum-gateway-commit

RUN cd /build && cmake -DCMAKE_BUILD_TYPE=Release . && make -j"$(nproc)"

# Runtime stage.
FROM debian:bookworm-slim

# Runtime libraries, plus netcat for the healthcheck and ca-certificates for
# TLS when libcurl fetches the pool pubkey over HTTPS.
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    libjansson4 \
    libmicrohttpd12 \
    libsodium23 \
    libcurl4 \
    netcat-traditional \
    && rm -rf /var/lib/apt/lists/*

# Host user/group IDs so the process can read bitcoind's .cookie and keeps host
# file ownership (same convention as the other services).
ARG USER_ID=1000
ARG GROUP_ID=1000

RUN groupadd -g ${GROUP_ID} datum && \
    useradd -u ${USER_ID} -g datum -m datum

# Copy the built binary and record exactly what this image runs.
COPY --from=builder /build/datum_gateway /app/datum_gateway
COPY --from=builder /datum-gateway-commit /etc/datum-gateway-commit

# Config is mounted read-only at /app/config; the directory itself is created
# here so the mount point exists even before a host path is supplied.
RUN mkdir -p /app/config && chown -R datum:datum /app

# Fail the build if the binary has unresolved shared libraries.
RUN ldd /app/datum_gateway

COPY --chown=datum:datum datum/entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

USER datum
WORKDIR /app

# Expose ports
# 23334: Stratum (miners connect here)
# 7152:  API/dashboard and the /NOTIFY endpoint
EXPOSE 23334 7152

# The gateway serves Stratum on the port set in the config (23334 by default).
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD nc -z 127.0.0.1 23334 || exit 1

ENTRYPOINT ["/entrypoint.sh"]
CMD ["/app/datum_gateway", "--config", "/app/config/config.json"]
