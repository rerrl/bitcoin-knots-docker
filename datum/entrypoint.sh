#!/bin/sh
set -eu

# Everything is configured in /app/config/config.json, which is mounted read-only
# from ${DATUM_CONFIG_PATH} on the host. See the README section
# "Mining (DATUM Gateway)" for the setup step.

CONFIG=/app/config/config.json

if [ -d "$CONFIG" ]; then
    echo "ERROR: $CONFIG is a directory, not a file." >&2
    echo "Mount a single config file, e.g. DATUM_CONFIG_PATH=./datum-config with" >&2
    echo "./datum-config/config.json inside it (README: Mining (DATUM Gateway))." >&2
    exit 1
fi

if [ ! -f "$CONFIG" ]; then
    echo "ERROR: no gateway config found at $CONFIG" >&2
    echo "Create one from the example and point DATUM_CONFIG_PATH at its directory:" >&2
    echo "  mkdir -p datum-config" >&2
    echo "  cp datum/datum_gateway_config.example.json datum-config/config.json" >&2
    echo "See the README section \"Mining (DATUM Gateway)\"." >&2
    exit 1
fi

exec "$@"
