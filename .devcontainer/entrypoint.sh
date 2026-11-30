#!/bin/bash
set -euo pipefail

# Fail-closed firewall initialization when ENABLE_FIREWALL=true (default)
if [ "${ENABLE_FIREWALL:-true}" = "true" ]; then
    if [ "$(id -u)" -ne 0 ]; then
        echo "ERROR: ENABLE_FIREWALL=true requires container startup as root to initialize iptables (before dropping to 'node')." >&2
        echo "       Remove 'user:' overrides in docker-compose or explicitly set ENABLE_FIREWALL=false to disable." >&2
        exit 1
    fi
    if ! command -v iptables >/dev/null 2>&1; then
        echo "ERROR: iptables not found; cannot enforce firewall." >&2
        exit 1
    fi
    if ! /usr/local/bin/init-firewall.sh; then
        echo "ERROR: Firewall initialization failed (check --cap-add=NET_ADMIN). Refusing to start unprotected." >&2
        echo "       Set ENABLE_FIREWALL=false only if you intentionally want to run without network isolation." >&2
        exit 1
    fi
fi

# If executed as root, drop ALL capabilities (bounding, inheritable, ambient),
# enforce NoNewPrivs, and switch real/effective/saved UID+GID to 'node' in a
# single exec without spawning an intermediate shell.
if [ "$(id -u)" -eq 0 ]; then
    export HOME=/home/node USER=node LOGNAME=node
    exec setpriv \
        --reuid="$(id -u node)" \
        --regid="$(id -g node)" \
        --init-groups \
        --inh-caps=-all \
        --ambient-caps=-all \
        --bounding-set=-all \
        --no-new-privs \
        -- "$@"
else
    exec "$@"
fi
