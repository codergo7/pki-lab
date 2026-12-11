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
install -m 755 "$SRC/haproxy-push-cert" /usr/local/bin/haproxy-push-cert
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
# lego RENEWS a stored cert with the names stored in it, and ignores a changed LEGO_DOMAINS.
# So when the name set changed, archive the stored cert: the next "lego run" places a new order.
first="${EDGE_DOMAINS%%,*}"; stored="/var/lib/lego/certificates/${first}.crt"
if [[ -s "$stored" ]]; then
  have="$(openssl x509 -in "$stored" -noout -ext subjectAltName | tail -1 | tr -d ' ' | tr ',' '\n' | sed 's/^DNS://' | sort | paste -sd,)"
  want="$(tr ',' '\n' <<<"$EDGE_DOMAINS" | sort | paste -sd,)"
  if [[ "$have" != "$want" ]]; then
    mkdir -p /var/lib/lego/archive
    for f in /var/lib/lego/certificates/"${first}".*; do mv "$f" "/var/lib/lego/archive/$(basename "$f").$(date +%s)"; done
    echo "provision: edge names changed ($have -> $want): stored cert archived, lego will order a new one"
  fi
fi

# --- 6. HAProxy: placeholder certs so it can start before the real ones exist
#   app.pki.lab.pem  <- lego (ACME, phase 3)
#   lb-client.pem, ext.pki.lab.pem  <- cert-manager in the cluster, pushed by scripts/flows.sh (phase 6)
mkdir -p /etc/haproxy/certs /etc/haproxy/pki
chmod 750 /etc/haproxy/certs /etc/haproxy/pki; chown root:haproxy /etc/haproxy/certs /etc/haproxy/pki
for PEM in /etc/haproxy/certs/app.pki.lab.pem /etc/haproxy/pki/lb-client.pem /etc/haproxy/certs/ext.pki.lab.pem; do
  [[ -s "$PEM" ]] && continue
  tmp="$(mktemp -d)"
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 1 \
    -subj "/CN=placeholder (not trusted)" -keyout "$tmp/k" -out "$tmp/c" 2>/dev/null
  cat "$tmp/c" "$tmp/k" > "$PEM"; rm -rf "$tmp"
  chown haproxy:haproxy "$PEM"; chmod 600 "$PEM"
done
install -m 644 "$SRC/haproxy.cfg" /etc/haproxy/haproxy.cfg
haproxy -c -q -f /etc/haproxy/haproxy.cfg
systemctl enable -q haproxy
systemctl reload-or-restart haproxy

systemctl daemon-reload
systemctl enable -q lego-renew.timer
echo "provision: OK ($(haproxy -v | head -1))"
