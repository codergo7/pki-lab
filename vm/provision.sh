#!/usr/bin/env bash
# Runs INSIDE the load balancer VM as root (scripts/edge.sh copies it to /tmp/pki-lab and runs it).
# Idempotent. Inputs (env): BRIDGE_IP, DNS_PORT, HAPROXY_BRANCH, EDGE_DOMAINS
set -euo pipefail
: "${BRIDGE_IP:?}" "${DNS_PORT:?}" "${HAPROXY_BRANCH:?}" "${EDGE_DOMAINS:?}"
SRC=/tmp/pki-lab
export DEBIAN_FRONTEND=noninteractive

# --- 1. IPv4 first: the multipass network has no IPv6 route, and apt/curl would stall on AAAA answers
grep -q '^precedence ::ffff:0:0/96  100' /etc/gai.conf 2>/dev/null || echo 'precedence ::ffff:0:0/96  100' >> /etc/gai.conf
echo 'Acquire::ForceIPv4 "true";' > /etc/apt/apt.conf.d/99force-ipv4

# --- 2. Packages: HAProxy from the official PPA (pinned branch), socat for the runtime API, chrony for time
if ! haproxy -v 2>/dev/null | grep -q "version ${HAPROXY_BRANCH}\."; then
  add-apt-repository -y "ppa:vbernat/haproxy-${HAPROXY_BRANCH}" >/dev/null
  apt-get update -qq
  apt-get install -y -qq "haproxy=${HAPROXY_BRANCH}.*" socat chrony >/dev/null
fi
command -v socat >/dev/null || apt-get install -y -qq socat chrony >/dev/null

# --- 3. DNS: only *.pki.lab goes to the lab CoreDNS (routing domain "~pki.lab"); everything else as before
mkdir -p /etc/systemd/resolved.conf.d
cat > /etc/systemd/resolved.conf.d/pki-lab.conf <<EOF
[Resolve]
DNS=${BRIDGE_IP}:${DNS_PORT}
Domains=~pki.lab
EOF
systemctl restart systemd-resolved

# --- 4. Trust: our root in the VM's system trust store (curl, lego, HAProxy backends use it)
install -m 644 "$SRC/root.crt" /usr/local/share/ca-certificates/pki-lab-root.crt
update-ca-certificates >/dev/null 2>&1

# --- 5. lego + deploy hook + systemd timer
install -m 755 "$SRC/lego" /usr/local/bin/lego
install -m 755 "$SRC/lego-deploy-haproxy" /usr/local/bin/lego-deploy-haproxy
install -m 644 "$SRC/lego-renew.service" "$SRC/lego-renew.timer" /etc/systemd/system/
mkdir -p /etc/lego /var/lib/lego
chmod 700 /var/lib/lego
cat > /etc/lego/lego.env <<EOF
LEGO_SERVER=https://ca.pki.lab:9000/acme/acme/directory
LEGO_CA_CERTIFICATES=/usr/local/share/ca-certificates/pki-lab-root.crt
LEGO_EMAIL=ops@pki.lab
LEGO_ACCEPT_TOS=true
LEGO_DOMAINS=${EDGE_DOMAINS}
LEGO_KEY_TYPE=EC256
LEGO_HTTP=true
LEGO_HTTP_ADDRESS=127.0.0.1:8888
LEGO_PATH=/var/lib/lego
LEGO_LOG_FORMAT=text
EOF

# --- 6. HAProxy: a placeholder cert so it can start before the first ACME order
mkdir -p /etc/haproxy/certs
chmod 750 /etc/haproxy/certs; chown root:haproxy /etc/haproxy/certs
PEM=/etc/haproxy/certs/app.pki.lab.pem
if [[ ! -s "$PEM" ]]; then
  tmp="$(mktemp -d)"
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 1 \
    -subj "/CN=placeholder (not trusted)" -keyout "$tmp/k" -out "$tmp/c" 2>/dev/null
  cat "$tmp/c" "$tmp/k" > "$PEM"; rm -rf "$tmp"
  chown haproxy:haproxy "$PEM"; chmod 600 "$PEM"
fi
install -m 644 "$SRC/haproxy.cfg" /etc/haproxy/haproxy.cfg
haproxy -c -q -f /etc/haproxy/haproxy.cfg
systemctl enable -q haproxy
systemctl reload-or-restart haproxy

systemctl daemon-reload
systemctl enable -q lego-renew.timer
echo "provision: OK ($(haproxy -v | head -1))"
