#!/usr/bin/env bash
# Quick health check for the whole stack. Exits non-zero if anything is wrong.
# Usage: sudo ./healthcheck.sh
set -uo pipefail

NAME="<machine>.<tailnet>.ts.net"
CERT="/var/lib/tailscale/certs/$NAME.crt"
FAIL=0

# check "<label>" <command...>: prints OK/FAIL depending on the command's exit code
check() {
  local label="$1"; shift
  if "$@" >/dev/null 2>&1; then
    echo "  OK    $label"
  else
    echo "  FAIL  $label"
    FAIL=1
  fi
}

echo "Services"
for unit in tailscaled nginx matrix-synapse; do
  check "$unit" systemctl is-active --quiet "$unit"
done
# postgresql.service is only a wrapper that says "active (exited)";
# the real database runs as postgresql@<version>-main.
check "postgresql@<version>-main cluster" \
  bash -c "systemctl list-units --type=service --state=active --no-legend 'postgresql@*' | grep -q ."

echo "Ports"
LISTEN="$(ss -tln)"
check "PostgreSQL listening on 5432" grep -q ':5432 ' <<<"$LISTEN"
check "Synapse listening on 127.0.0.1:8009" grep -q '127.0.0.1:8009 ' <<<"$LISTEN"

echo "HTTP"
check "Synapse /health" curl -fsS http://127.0.0.1:8009/health
check "client API through nginx + TLS" curl -fsS "https://$NAME/_matrix/client/versions"

echo "Certificate"
check "certificate exists" test -f "$CERT"
check "certificate valid for 14+ days" \
  openssl x509 -checkend $((14*24*3600)) -noout -in "$CERT"

exit "$FAIL"
