#!/usr/bin/env bash
# Renew the Tailscale-issued TLS certificate and reload nginx.
# Tailscale certificates are valid for 90 days; run this monthly (see systemd/renew-cert.timer).
set -euo pipefail

NAME="<machine>.<tailnet>.ts.net"          # full MagicDNS name
CERT_DIR="/var/lib/tailscale/certs"        # must match ssl_certificate in the nginx config

mkdir -p "$CERT_DIR"
tailscale cert \
  --cert-file "$CERT_DIR/$NAME.crt" \
  --key-file  "$CERT_DIR/$NAME.key" \
  "$NAME"

chmod 644 "$CERT_DIR/$NAME.crt"
chmod 600 "$CERT_DIR/$NAME.key"

nginx -t
systemctl reload nginx

echo "Certificate valid until: $(openssl x509 -enddate -noout -in "$CERT_DIR/$NAME.crt" | cut -d= -f2)"
