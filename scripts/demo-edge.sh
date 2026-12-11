#!/usr/bin/env bash
# Demo: client -> load balancer (flow 1) and automatic renewal of the edge certificate.
# Doc: doc/03-edge-and-acme.md
#
#   make demo-edge                    press Enter between steps; waits for the next automatic renewal
#   make demo-edge FORCE_RENEW=1      trigger the renewal now (for a live talk)
#   make demo-edge AUTO=1             no pauses
#
# Read-only except: FORCE_RENEW=1 runs one forced lego renewal on the VM.
set -uo pipefail
. "$(dirname "$0")/lib.sh"

VM=pki-lb
ROOT_CRT="$LAB_ROOT/pki/root/root.crt"
EDGE_CRT="$LAB_ROOT/pki/edge/edge.crt"
FORCE_RENEW="${FORCE_RENEW:-0}"
[[ -f "$LAB_ROOT/build/edge.env" ]] || die "run 'make edge' first"
. "$LAB_ROOT/build/edge.env"
URL=https://app.pki.lab/
RES=(--resolve "app.pki.lab:443:$VM_IP" --resolve "pt.pki.lab:443:$VM_IP" --resolve "lb.pki.lab:443:$VM_IP")

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pki-demo-edge.XXXXXX")"
LOOP_PID=""
cleanup() { [[ -n "$LOOP_PID" ]] && kill "$LOOP_PID" 2>/dev/null; rm -rf "$WORK"; }
trap cleanup EXIT INT TERM

# multipass 1.17: exec hangs when stdout is a file, so always pipe
vm() { timeout 120 multipass exec "$VM" -- "$@" </dev/null | cat; return "${PIPESTATUS[0]}"; }
# served: fetch what HAProxy sends into $WORK/served-<n>.pem; prints the leaf serial
served() {
  openssl s_client -connect "$VM_IP:443" -servername app.pki.lab -showcerts </dev/null 2>/dev/null \
    | awk -v d="$WORK" '/BEGIN CERT/{n++; f=1} f{print > (d "/served-" n ".pem")} /END CERT/{f=0}'
  openssl x509 -in "$WORK/served-1.pem" -noout -serial 2>/dev/null | cut -d= -f2
}

echo "${B}Flow 1: client -> load balancer, and automatic renewal${R}  ${DIM}(VM $VM_IP)${R}"

# ---------------------------------------------------------------------------
step "Names first" "The lab DNS (pki-dns) answers for pki.lab. The laptop asks it directly; the VM uses it via systemd-resolved."
why "a certificate binds a NAME to a key. No name resolution, no ACME validation and no hostname check."
show_cmd "dig @$BRIDGE_IP -p $DNS_PORT app.pki.lab"
for n in app ca; do info "$n.pki.lab -> $(dig +short @"$BRIDGE_IP" -p "$DNS_PORT" "$n.pki.lab")"; done
ok=0; [[ "$(dig +short @"$BRIDGE_IP" -p "$DNS_PORT" app.pki.lab)" == "$VM_IP" ]] && ok=1
check "$ok" "app.pki.lab resolves to the load balancer VM"

# ---------------------------------------------------------------------------
step "What HAProxy sends: leaf + intermediate, never the root" \
  "openssl s_client -showcerts prints every certificate in the handshake."
why "the server must send its intermediate; the client must already have the root. That split is the whole trust model."
show_cmd "openssl s_client -connect app.pki.lab:443 -servername app.pki.lab -showcerts"
SERIAL0="$(served)"
openssl s_client -connect "$VM_IP:443" -servername app.pki.lab -showcerts </dev/null 2>/dev/null | grep -E '^ *[0-9] s:|^ *i:' | sed 's/^/  /'
n="$(ls "$WORK"/served-*.pem | wc -l)"
ok=0; [[ "$n" == 2 ]] && ok=1; check "$ok" "2 certificates sent (leaf + Edge CA G1)"
ok=0; cmp -s <(openssl x509 -in "$WORK/served-2.pem" -outform der) <(openssl x509 -in "$EDGE_CRT" -outform der) && ok=1
check "$ok" "the 2nd one is exactly our Edge intermediate"

# ---------------------------------------------------------------------------
step "Inside the leaf: SAN, EKU, lifetime" "Our step-ca template allows serverAuth only; ACME put both names in the SAN."
why "browsers and curl ignore the CN since years: only the SAN counts. EKU says what the key may be used for."
L="$WORK/served-1.pem"
openssl x509 -in "$L" -noout -subject -issuer -dates -ext subjectAltName,extendedKeyUsage,keyUsage | sed 's/^/    /'
ok=0; openssl x509 -in "$L" -noout -ext subjectAltName | grep -q 'DNS:app.pki.lab' \
  && openssl x509 -in "$L" -noout -ext subjectAltName | grep -q 'DNS:pt.pki.lab' && ok=1
check "$ok" "SAN holds app.pki.lab and pt.pki.lab"
ok=0; [[ "$(openssl x509 -in "$L" -noout -ext extendedKeyUsage | tail -1 | xargs)" == "TLS Web Server Authentication" ]] && ok=1
check "$ok" "EKU is serverAuth only (template step-ca/edge-leaf.tpl)"
nb="$(date -d "$(openssl x509 -in "$L" -noout -startdate | cut -d= -f2)" +%s)"
na="$(date -d "$(openssl x509 -in "$L" -noout -enddate | cut -d= -f2)" +%s)"
info "lifetime: $(( (na - nb) / 60 )) min (step-ca backdates notBefore by 1 min against clock skew)"
ok=0; (( na - nb <= 15 * 60 )) && ok=1; check "$ok" "short-lived: $(( (na - nb) / 60 )) minutes"

# ---------------------------------------------------------------------------
step "The client side: root.crt is all you need" "Three verifiers, one answer."
why "curl/OpenSSL (C), Go crypto/x509 and the hostname check: each one can fail on its own."
show_cmd "curl --cacert pki/root/root.crt $URL"
expect_ok "curl with root.crt: $(curl -sS --cacert "$ROOT_CRT" "${RES[@]}" "$URL" 2>&1 | tr -d '\n')" \
  curl -fsS --cacert "$ROOT_CRT" "${RES[@]}" "$URL"
expect_ok "curl https://pt.pki.lab/ (the 2nd SAN) works too" curl -fsS --cacert "$ROOT_CRT" "${RES[@]}" https://pt.pki.lab/
expect_ok "openssl verify with root only + the chain from the handshake" \
  openssl verify -CAfile "$ROOT_CRT" -untrusted "$WORK/served-2.pem" -purpose sslserver "$L"
cat "$WORK/served-1.pem" "$WORK/served-2.pem" > "$WORK/fullchain.pem"
expect_ok "Go x509 (as a Go client would) incl. hostname app.pki.lab" \
  x509check -roots "$ROOT_CRT" -usage server -dns app.pki.lab "$WORK/fullchain.pem"

# ---------------------------------------------------------------------------
step "Three ways to get it wrong" "Same server, same cert, different client mistakes."
why "these are the first three entries of the failure gallery (phase 7)."
expect_fail "no root (the laptop's system trust store)" 'unable to get local issuer certificate' \
  curl -sS "${RES[@]}" "$URL"
expect_fail "a name that is not in the SAN (lb.pki.lab resolves to the same VM)" 'no alternative certificate subject name matches|does not match target host' \
  curl -sS --cacert "$ROOT_CRT" "${RES[@]}" https://lb.pki.lab/
expect_fail "the IP address instead of a name" 'no alternative certificate subject name matches|does not match target host' \
  curl -sS --cacert "$ROOT_CRT" "https://$VM_IP/"

# ---------------------------------------------------------------------------
step "How the cert got there: ACME http-01" \
  "lego (VM) -> step-ca: new order -> step-ca fetches http://app.pki.lab/.well-known/acme-challenge/<token> -> finalize."
why "ACME proves control of the NAME: the CA connects to the name itself. Only who controls app.pki.lab:80 can answer."
info "${B}step-ca side${R} (validations it performed):"
docker logs pki-ca 2>&1 | grep -E 'path=/acme/acme/(new-order|challenge/|order/[^ ]*/finalize)' | tail -4 \
  | sed -E 's/.*time="([^"]+)".* method=([A-Z]+) .* path=([^ ]+) .* status=([0-9]+).*/    \1 \2 \3 -> \4/' \
  | sed -E 's#/([A-Za-z0-9]{12})[A-Za-z0-9]{8,}#/\1…#g'
info "${B}VM side${R} (lego state in /var/lib/lego, ACME account + certificates):"
vm sudo find /var/lib/lego -maxdepth 3 -type f | sed 's/^/    /'
ok=0; vm sudo test -f /var/lib/lego/certificates/app.pki.lab.key && ok=1
check "$ok" "the private key was generated ON the VM and never left it (only the CSR went to step-ca)"

# ---------------------------------------------------------------------------
step "Automatic renewal, live, with traffic" \
  "A loop sends 1 request/second. lego's timer renews at ~half the lifetime and swaps the cert via the runtime API."
why "short-lived certs only work if renewal is boring: no reload, no dropped request, no human."
(
  ok=0; bad=0
  while :; do
    if curl -fsS --max-time 2 --cacert "$ROOT_CRT" "${RES[@]}" "$URL" >/dev/null 2>&1; then ok=$((ok+1)); else bad=$((bad+1)); fi
    echo "$ok $bad" > "$WORK/loop"; sleep 1
  done
) &
LOOP_PID=$!
if [[ "$FORCE_RENEW" == 1 ]]; then
  show_cmd "lego run --renew-force   (on the VM, same config as the timer)"
  vm sudo bash -c 'set -a; . /etc/lego/lego.env; set +a; lego run --renew-force --no-random-sleep --deploy-hook /usr/local/bin/lego-deploy-haproxy' 2>&1 | grep -E 'lego-deploy|level=ERROR' | sed 's/^/  /'
fi
na="$(date -d "$(openssl x509 -in "$L" -noout -enddate | cut -d= -f2)" +%s)"
deadline=$(( na + 30 ))
info "serial now: $SERIAL0   expires: $(date -d "@$na" +%T)   waiting for a new serial (at most until $(date -d "@$deadline" +%T))"
while :; do
  s="$(served)"
  [[ -n "$s" && "$s" != "$SERIAL0" ]] && break
  (( $(date +%s) > deadline )) && break
  printf '\r  %s  serial %s  requests ok/failed: %s ' "$(date +%T)" "${s:0:12}…" "$(tr ' ' / < "$WORK/loop" 2>/dev/null)"
  sleep 5
done
echo
sleep 3
read -r okc badc < "$WORK/loop"
ok=0; [[ -n "$s" && "$s" != "$SERIAL0" ]] && ok=1
check "$ok" "renewed: serial $SERIAL0 -> $s"
info "$(vm sudo journalctl -t lego-deploy -n 1 -o short-iso --no-pager)"
ok=0; [[ "$badc" == 0 && "$okc" -gt 0 ]] && ok=1
check "$ok" "zero failed requests during the swap ($okc ok, $badc failed)"
nb2="$(date -d "$(openssl x509 -in "$WORK/served-1.pem" -noout -startdate | cut -d= -f2)" +%s)"
ok=0; (( nb2 > nb )) && ok=1; check "$ok" "the new cert starts later ($(date -d "@$nb2" +%T)) than the old one ($(date -d "@$nb" +%T))"

summary
