# Install the local CA and generate the wildcard cert for every domain in ./hosts.
# Run it after adding a domain there; a no-op when the cert already matches.
certs:
    ./certs.sh

# Write the domains from ./hosts into /etc/hosts (hostctl profile "dev-proxy")
hosts:
    sudo "$(command -v hostctl)" replace dev-proxy --from hosts

# Show hostctl profiles currently in /etc/hosts
hosts-list:
    hostctl list

up: certs
    docker compose up -d

down:
    docker compose down

# Print this machine's OpenObserve ingestion token, ready to paste into a project's docker/.env
openobserve-token:
    @printf 'OTLP_TOKEN=Basic %s\n' "$(curl -sf -u 'root@example.com:Complexpass#123' https://openobserve.local/api/default/passcode | sed -E 's/.*"passcode":"([^"]+)".*/\1/' | xargs -I{} printf 'root@example.com:{}' | base64)"
