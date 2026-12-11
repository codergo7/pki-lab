#!/usr/bin/env bash
# Phase 3: the edge. DNS (CoreDNS) + online CA (step-ca, Edge intermediate) + load balancer VM
# (multipass, HAProxy) + ACME client (lego). Doc: doc/03-edge-and-acme.md
#
#   make edge                 (AUTO=1: no pauses)
#
# Idempotent. Creates/updates only: VM "pki-lb", containers "pki-dns" and "pki-ca",
# Docker network "pki-lab". A container is recreated when its rendered config changed.
set -uo pipefail
. "$(dirname "$0")/lib.sh"

VM="${VM:-pki-lb}"
VM_IMAGE="${VM_IMAGE:-26.04}"
NETWORK="${NETWORK:-pki-lab}"
SUBNET="${SUBNET:-172.30.0.0/24}"
DNS_IP=172.30.0.53
# 5353 is mDNS (avahi, browsers) and 53 on the bridge is multipass's dnsmasq
DNS_PORT="${DNS_PORT:-1053}"
CA_IP=172.30.0.9
COREDNS_IMAGE="coredns/coredns:${COREDNS_VERSION:?set by the Makefile}"
STEP_CA_IMAGE="smallstep/step-ca:${STEP_CA_VERSION:?set by the Makefile}"
HAPROXY_BRANCH="${HAPROXY_BRANCH:?set by the Makefile}"
EDGE_CERT_DURATION="${EDGE_CERT_DURATION:-10m}"
EDGE_DOMAINS="${EDGE_DOMAINS:-app.pki.lab}"   # pt.pki.lab is passthrough (phase 6): the LB never uses a cert for it
ROOT_CRT="$LAB_ROOT/pki/root/root.crt"
EDGE_CRT="$LAB_ROOT/pki/edge/edge.crt"
B_DIR="$LAB_ROOT/build"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pki-edge.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT INT TERM

# multipass 1.17 quirk: "multipass exec" hangs when its stdout is a regular file, so always pipe it
vm() { timeout 300 multipass exec "$VM" -- "$@" </dev/null | cat; return "${PIPESTATUS[0]}"; }
# run_container NAME HASH docker-run-args...: (re)create a container when its config hash changed
run_container() {
  local name="$1" hash="$2"; shift 2
  if [[ "$(docker inspect -f '{{index .Config.Labels "pki-lab.hash"}}' "$name" 2>/dev/null)" == "$hash" ]] \
     && [[ "$(docker inspect -f '{{.State.Running}}' "$name" 2>/dev/null)" == true ]]; then
    info "$name is up to date"; return 0
  fi
  docker rm -f "$name" >/dev/null 2>&1
  docker run -d --name "$name" --label "pki-lab.hash=$hash" --restart unless-stopped "$@" >/dev/null \
    && info "${GREEN}started${R} $name"
}

echo "${B}PKI lab: the edge (DNS, step-ca, load balancer VM, ACME)${R}"

# ---------------------------------------------------------------------------
step "Preflight"
why "the Edge CA key and the lab network come from earlier phases; the tools are pinned binaries in ./bin."
for c in docker multipass dig envsubst; do command -v "$c" >/dev/null || die "missing: $c"; done
for f in "$LAB_ROOT/bin/lego" "$LAB_ROOT/bin/step" "$EDGE_CRT" "$LAB_ROOT/pki/edge/edge.key" "$LAB_ROOT/secrets/edge.pass"; do
  [[ -f "$f" ]] || die "missing $f (run 'make tools-edge' and 'make ceremony')"
done
# the lab network (also used by kind); created here too, so the edge can come up before the cluster
if ! docker network inspect "$NETWORK" >/dev/null 2>&1; then
  docker network create --driver bridge --subnet "$SUBNET" -o com.docker.network.bridge.enable_ip_masquerade=true "$NETWORK" >/dev/null \
    && info "created Docker network $NETWORK ($SUBNET)"
fi
expect_ok "Edge CA chains to our root" openssl verify -CAfile "$ROOT_CRT" "$EDGE_CRT"

# ---------------------------------------------------------------------------
step "The load balancer VM: $VM (multipass, Ubuntu $VM_IMAGE)" \
  "A real VM: its own kernel, its own trust store, its own network, outside Docker."
why "the LB is outside the cluster in real life. Ubuntu 26.04 because the HAProxy ${HAPROXY_BRANCH} PPA only builds for it."
if ! multipass info "$VM" >/dev/null 2>&1; then
  show_cmd "multipass launch $VM_IMAGE --name $VM --cpus 2 --memory 2G --disk 10G"
  timeout 600 multipass launch "$VM_IMAGE" --name "$VM" --cpus 2 --memory 2G --disk 10G >/dev/null 2>&1 || die "multipass launch failed"
fi
# JSON, not CSV: multipass 1.17 added a "Zone" column to the CSV output
vm_info() { multipass info "$VM" --format json | python3 -c "import json,sys;i=json.load(sys.stdin)['info']['$VM'];print(i['$1'] if '$1'!='ipv4' else (i['ipv4'] or [''])[0])"; }
[[ "$(vm_info state)" == Running ]] || timeout 300 multipass start "$VM" >/dev/null 2>&1
VM_IP="$(vm_info ipv4)"
[[ "$VM_IP" =~ ^[0-9.]+$ ]] || die "could not read the VM's IPv4 address (got '$VM_IP')"
# The host's address on the multipass bridge: the source the kernel uses to reach the VM
BRIDGE_IP="$(ip -o route get "$VM_IP" | grep -oP 'src \K[0-9.]+')"
BRIDGE_DEV="$(ip -o route get "$VM_IP" | grep -oP 'dev \K\S+')"
[[ "$BRIDGE_IP" =~ ^[0-9.]+$ ]] || die "could not find the host's address on the VM bridge"
info "VM $VM: $VM_IP   host on the bridge ($BRIDGE_DEV): $BRIDGE_IP"
ok=0; vm grep -q "VERSION_ID=\"${VM_IMAGE}\"" /etc/os-release && ok=1
check "$ok" "VM runs Ubuntu $VM_IMAGE"
mkdir -p "$B_DIR"; printf 'VM_IP=%s\nBRIDGE_IP=%s\nBRIDGE_DEV=%s\nDNS_PORT=%s\n' "$VM_IP" "$BRIDGE_IP" "$BRIDGE_DEV" "$DNS_PORT" > "$B_DIR/edge.env"

# ---------------------------------------------------------------------------
step "DNS: CoreDNS for pki.lab (container pki-dns, $DNS_IP)" \
  "Published on $BRIDGE_IP:$DNS_PORT for the VM (53 = multipass's dnsmasq, 5353 = mDNS)."
why "ACME validates a NAME: step-ca must resolve app.pki.lab to the VM, and the VM must find ca.pki.lab."
mkdir -p "$B_DIR/dns"
cp "$LAB_ROOT/dns/Corefile" "$B_DIR/dns/Corefile"
SERIAL="$(date +%s)" VM_IP="$VM_IP" BRIDGE_IP="$BRIDGE_IP" envsubst '${VM_IP} ${BRIDGE_IP} ${SERIAL}' < "$LAB_ROOT/dns/db.pki.lab.tpl" > "$WORK/zone"
# keep the old serial when nothing else changed, so the file (and the container hash) is stable
if [[ -f "$B_DIR/dns/db.pki.lab" ]] && diff -q <(grep -v SOA "$WORK/zone") <(grep -v SOA "$B_DIR/dns/db.pki.lab") >/dev/null; then :
else cp "$WORK/zone" "$B_DIR/dns/db.pki.lab"; fi
run_container pki-dns "$(cat "$B_DIR/dns/Corefile" "$LAB_ROOT/dns/db.pki.lab.tpl" | sha256sum | cut -c1-12)-$BRIDGE_IP-$VM_IP" \
  --network "$NETWORK" --ip "$DNS_IP" \
  -p "$BRIDGE_IP:$DNS_PORT:53/udp" -p "$BRIDGE_IP:$DNS_PORT:53/tcp" \
  -v "$B_DIR/dns:/etc/coredns:ro" "$COREDNS_IMAGE" -conf /etc/coredns/Corefile
sleep 1
a="$(dig +short +time=2 +tries=3 @"$BRIDGE_IP" -p "$DNS_PORT" app.pki.lab)"
ok=0; [[ -n "$a" && "$a" == "$VM_IP" ]] && ok=1; check "$ok" "app.pki.lab -> $a (the VM)"
a="$(dig +short +time=2 +tries=3 @"$BRIDGE_IP" -p "$DNS_PORT" ca.pki.lab)"
ok=0; [[ -n "$a" && "$a" == "$BRIDGE_IP" ]] && ok=1; check "$ok" "ca.pki.lab  -> $a (host bridge IP, published step-ca port)"

# ---------------------------------------------------------------------------
step "step-ca: the online Edge CA (container pki-ca, $CA_IP)" \
  "It signs with OUR Edge intermediate (encrypted key + password file), not with a CA it generates itself." \
  "Provisioner 'acme': http-01 only, default lifetime $EDGE_CERT_DURATION, template = serverAuth only."
why "the root stays offline; only the intermediate is online, and it can only issue server certs under pki.lab (name constraints)."
mkdir -p "$B_DIR/step-ca/"{config,certs,templates,db}
EDGE_CERT_DURATION="$EDGE_CERT_DURATION" envsubst < "$LAB_ROOT/step-ca/ca.json.tpl" > "$B_DIR/step-ca/config/ca.json"
cp "$LAB_ROOT/step-ca/edge-leaf.tpl" "$B_DIR/step-ca/templates/"
cp "$ROOT_CRT" "$B_DIR/step-ca/certs/root_ca.crt"
cp "$EDGE_CRT" "$B_DIR/step-ca/certs/intermediate_ca.crt"
run_container pki-ca "$(cat "$B_DIR/step-ca/config/ca.json" "$B_DIR/step-ca/templates/edge-leaf.tpl" "$EDGE_CRT" | sha256sum | cut -c1-12)-$BRIDGE_IP" \
  --network "$NETWORK" --ip "$CA_IP" --dns "$DNS_IP" -p "$BRIDGE_IP:9000:9000" \
  -v "$B_DIR/step-ca/config:/home/step/config:ro" \
  -v "$B_DIR/step-ca/certs:/home/step/certs:ro" \
  -v "$B_DIR/step-ca/templates:/home/step/templates:ro" \
  -v "$B_DIR/step-ca/db:/home/step/db" \
  -v "$LAB_ROOT/pki/edge/edge.key:/home/step/secrets/intermediate_ca_key:ro" \
  -v "$LAB_ROOT/secrets/edge.pass:/home/step/secrets/password:ro" \
  "$STEP_CA_IMAGE"
CA_URL="https://ca.pki.lab:9000"
RESOLVE=(--resolve "ca.pki.lab:9000:$BRIDGE_IP")
for _ in $(seq 1 30); do curl -fsS --cacert "$ROOT_CRT" "${RESOLVE[@]}" "$CA_URL/health" >/dev/null 2>&1 && break; sleep 1; done
expect_ok "step-ca /health over TLS, verified with root.crt only" curl -fsS --cacert "$ROOT_CRT" "${RESOLVE[@]}" "$CA_URL/health"
openssl s_client -connect "$BRIDGE_IP:9000" -servername ca.pki.lab -showcerts </dev/null 2>/dev/null \
  | awk '/BEGIN CERT/{n++} {print > "'"$WORK"'/ca-tls-" n ".pem"}'
info "step-ca's own TLS cert: $(openssl x509 -in "$WORK/ca-tls-1.pem" -noout -subject -ext subjectAltName 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g')"
ok=0; openssl x509 -in "$WORK/ca-tls-1.pem" -noout -issuer | grep -q 'Edge CA G1' && ok=1
check "$ok" "step-ca's TLS cert is issued by the Edge CA (it eats its own dog food)"
expect_ok "ACME directory is served" curl -fsS --cacert "$ROOT_CRT" "${RESOLVE[@]}" "$CA_URL/acme/acme/directory"

# ---------------------------------------------------------------------------
step "Provision the VM: HAProxy ${HAPROXY_BRANCH}, lego, trust store, DNS" \
  "vm/provision.sh runs inside the VM (idempotent). The root goes into /usr/local/share/ca-certificates."
why "the VM is a separate machine: it needs its own trust store and its own resolver before it can talk ACME."
vm mkdir -p /tmp/pki-lab
for f in "$LAB_ROOT/vm/provision.sh" "$LAB_ROOT/vm/haproxy.cfg" "$LAB_ROOT/vm/lego-deploy-haproxy" "$LAB_ROOT/vm/haproxy-push-cert" \
         "$LAB_ROOT/vm/lego-renew.service" "$LAB_ROOT/vm/lego-renew.timer" "$LAB_ROOT/bin/lego" "$ROOT_CRT"; do
  timeout 120 multipass transfer "$f" "$VM:/tmp/pki-lab/" || die "transfer $f failed"
done
vm sudo env BRIDGE_IP="$BRIDGE_IP" DNS_PORT="$DNS_PORT" HAPROXY_BRANCH="$HAPROXY_BRANCH" EDGE_DOMAINS="$EDGE_DOMAINS" \
  bash /tmp/pki-lab/provision.sh 2>&1 | tail -3 | sed 's/^/  /'
ok=0; vm haproxy -v 2>/dev/null | grep -q "version ${HAPROXY_BRANCH}\." && ok=1
check "$ok" "HAProxy $(vm haproxy -v 2>/dev/null | head -1 | awk '{print $3}') installed (branch ${HAPROXY_BRANCH} LTS)"
a="$(vm resolvectl query --legend=no ca.pki.lab 2>/dev/null | awk '{print $2; exit}')"
ok=0; [[ -n "$a" && "$a" == "$BRIDGE_IP" ]] && ok=1; check "$ok" "VM resolves ca.pki.lab -> $a via pki-dns"
expect_ok "VM reaches step-ca and trusts it via its system trust store (no --cacert)" \
  vm curl -fsS --max-time 10 https://ca.pki.lab:9000/health

# ---------------------------------------------------------------------------
step "First ACME order: lego -> step-ca (http-01) -> HAProxy runtime API" \
  "lego answers the challenge on 127.0.0.1:8888 behind HAProxy :80, then the deploy hook swaps the cert in."
why "this is the whole edge lifecycle in one command; the systemd timer repeats it every minute and renews when due."
show_cmd "systemctl start lego-renew.service   (lego run --no-random-sleep --deploy-hook ...)"
vm sudo systemctl start lego-renew.service
vm sudo journalctl -u lego-renew.service -n 30 --no-pager -o cat 2>/dev/null \
  | grep -E 'lego-deploy|Server responded|validated|Obtaining|Renew|certificate|error' | tail -6 | sed 's/^/  /'
vm sudo systemctl start lego-renew.timer
vm sudo cat /etc/haproxy/certs/app.pki.lab.pem > "$WORK/served.pem"
ok=0; openssl x509 -in "$WORK/served.pem" -noout -issuer 2>/dev/null | grep -q 'Edge CA G1' && ok=1
check "$ok" "HAProxy's cert file is now issued by the Edge CA (placeholder replaced)"
ok=0; [[ "$(vm systemctl is-active lego-renew.timer)" == active ]] && ok=1
check "$ok" "lego-renew.timer is active (checks every 60 s)"

# ---------------------------------------------------------------------------
step "Client -> LB: the laptop, with only root.crt" \
  "curl resolves app.pki.lab to the VM (--resolve: no change to your /etc/hosts)."
why "the end-to-end proof: the server sends leaf + Edge intermediate, the client only needs the root."
show_cmd "curl --cacert pki/root/root.crt --resolve app.pki.lab:443:$VM_IP https://app.pki.lab/lb"
out="$(curl -sS --cacert "$ROOT_CRT" --resolve "app.pki.lab:443:$VM_IP" https://app.pki.lab/lb 2>&1)"
info "→ $out"
ok=0; [[ "$out" == pki-lb:* ]] && ok=1; check "$ok" "curl --cacert root.crt https://app.pki.lab works"
expect_fail "without our root (system trust store only): refused" 'unable to get local issuer certificate|self-signed certificate in certificate chain' \
  curl -sS --resolve "app.pki.lab:443:$VM_IP" https://app.pki.lab/lb

summary
