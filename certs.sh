#!/usr/bin/env bash
set -euo pipefail

# Installs the local CA and regenerates certs/wildcard.local.{crt,key} from the
# domains in ./hosts. Idempotent: adding a domain to ./hosts and re-running is
# all it takes to get a cert for it, and it does nothing when the cert already
# matches, so `just up` can call it every time.

ROOT="$(cd "$(dirname "$0")" && pwd)"
CERT_DIR="$ROOT/certs"
HOSTS_FILE="$ROOT/hosts"
CRT="$CERT_DIR/wildcard.local.crt"
KEY="$CERT_DIR/wildcard.local.key"

if ! command -v mkcert &>/dev/null; then
  echo "mkcert not found. Install the project tools first:"
  echo "  mise install"
  exit 1
fi

# Cheap and idempotent — keeps a fresh machine working even when the cert below
# is already up to date and nothing would be generated.
mkcert -install

# Containers that call a dev-proxy host over HTTPS (e.g. an app server talking to
# https://songbook.local) must trust this CA too: projects mount certs/ and point their
# HTTP client at certs/rootCA.pem. Copied on every run, so a reinstalled CA is picked up.
mkdir -p "$CERT_DIR"
cp "$(mkcert -CAROOT)/rootCA.pem" "$CERT_DIR/rootCA.pem"

# ./hosts is the single source of truth. Every base domain listed there gets a
# "*.base" + "base" pair, so a new subdomain — here or in another repo's own
# hostctl profile — is already covered and only a new base domain needs a cert.
wanted_domains() {
  awk '$1 == "127.0.0.1" {
         for (i = 2; i <= NF; i++) {
           if ($i ~ /^#/) break
           n = split($i, part, ".")
           if (n < 2) continue
           base = part[n - 1] "." part[n]
           print "*." base
           print base
         }
       }
       END { print "localhost" }' "$HOSTS_FILE" | sort -u
}

cert_domains() {
  openssl x509 -in "$CRT" -noout -ext subjectAltName 2>/dev/null |
    tr ',' '\n' | sed -n 's/.*DNS://p' | tr -d ' ' | sort -u
}

WANTED="$(wanted_domains)"

if [[ -f "$CRT" && -f "$KEY" ]] &&
   [[ "$WANTED" == "$(cert_domains)" ]] &&
   openssl x509 -in "$CRT" -noout -checkend $((30 * 86400)) >/dev/null 2>&1; then
  echo "Certs already cover every domain in ./hosts — nothing to do."
  exit 0
fi

mkdir -p "$CERT_DIR"

DOMAINS=()
while IFS= read -r domain; do DOMAINS+=("$domain"); done <<<"$WANTED"

mkcert -cert-file "$CRT" -key-file "$KEY" "${DOMAINS[@]}"

echo "Certs generated in $CERT_DIR for ${#DOMAINS[@]} names."

# Traefik loads the default certificate at startup and does not watch the cert
# files, so it needs a restart to serve the new one.
if [[ -n "$(docker compose -f "$ROOT/docker-compose.yml" ps -q traefik 2>/dev/null)" ]]; then
  docker compose -f "$ROOT/docker-compose.yml" restart traefik
fi
