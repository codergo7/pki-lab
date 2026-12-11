#!/usr/bin/env bash
# Demo: the certificate lifecycle (phase 7). Doc: doc/07-lifecycle-and-failures.md
#   1. renewal: ACME at the LB, cert-manager renewBefore (+ forced renewal), Istio workload rotation
#   2. revocation with step-ca: CRL, and why clients do not care unless they are told to
#   3. fix the phase 5 finding: the mesh trusts ONLY the Mesh CA (narrow anchor), with traffic running
#   4. rotate the mesh intermediate G1 -> G2 with an overlapping trust bundle, with traffic running (and back)
#
#   make demo-lifecycle                  press Enter between steps
#   make demo-lifecycle AUTO=1           run straight through (about 5 minutes, mostly rolling restarts)
#   SKIP_ROTATION=1 make demo-lifecycle  renewals, revocation and the anchor fix only (about 3 minutes)
#   ROTATE_BACK=0 make demo-lifecycle    stay on Mesh CA G2 at the end (make istio-csr would not know it: see doc 07)
#
# Needs phase 5B (istio-csr) and phase 6. State it leaves behind ON PURPOSE: the narrow mesh anchor (step 3).
# make istio-csr keeps it; MESH_ANCHOR=root make istio-csr resets it.
set -uo pipefail
. "$(dirname "$0")/lib.sh"

export KUBECONFIG="$LAB_ROOT/.kube/config"
VM="${VM:-pki-lb}"
ROTATE_BACK="${ROTATE_BACK:-1}"
SKIP_ROTATION="${SKIP_ROTATION:-0}"   # 1: stop after the anchor fix (about 3 minutes instead of 12)
ROOT_CRT="$LAB_ROOT/pki/root/root.crt"
ROOT_KEY="$LAB_ROOT/pki/root/root.key"
ROOT_PASS="$LAB_ROOT/secrets/root.pass"
G1="$LAB_ROOT/pki/mesh/mesh"
G2="$LAB_ROOT/pki/mesh-g2/mesh-g2"
CNF="$LAB_ROOT/ceremony/ca-profiles.cnf"
[[ -f "$LAB_ROOT/build/edge.env" ]] || die "run 'make edge' first"
. "$LAB_ROOT/build/edge.env"
helm -n istio-system status cert-manager-istio-csr >/dev/null 2>&1 || die "run 'make istio-csr' first (this demo needs istio-csr)"
kubectl -n app get deploy secure >/dev/null 2>&1 || die "run 'make flows' first"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pki-demo-life.XXXXXX")"
LOOP_PID=""
cleanup() {
  [[ -n "$LOOP_PID" ]] && kill "$LOOP_PID" 2>/dev/null
  timeout 60 multipass exec "$VM" -- sudo systemctl start lego-renew.timer </dev/null >/dev/null 2>&1
  rm -rf "$WORK"
}
trap cleanup EXIT INT TERM

vm() { timeout 300 multipass exec "$VM" -- "$@" </dev/null | cat; return "${PIPESTATUS[0]}"; }
fpr() { openssl x509 -noout -fingerprint -sha256 "$@" | cut -d= -f2; }
fprs() { # fingerprints of every cert in a PEM bundle on stdin, sorted, one line
  awk '/BEGIN CERT/{n++} {print > (D "/b" n ".pem")}' D="$WORK" ; for f in "$WORK"/b*.pem; do fpr -in "$f"; done | sort | paste -sd,; rm -f "$WORK"/b*.pem; }
nz() { sed 's/^0*//' | tr a-f A-F; }   # serial: no leading zeros, upper case
served_serial() { openssl s_client -connect "$1" -servername "$2" </dev/null 2>/dev/null | openssl x509 -noout -serial 2>/dev/null | cut -d= -f2 | nz; }
cn_of() { openssl x509 -noout -issuer -nameopt multiline "$@" | awk -F'= ' '/commonName/{print $2}'; }

# ---- traffic: laptop -> LB -> gateway -> web (edge + gateway + mesh hop), every 0.3 s, failures with time
loop_start() {
  : > "$WORK/ok"; : > "$WORK/fail"
  ( while [[ ! -f "$WORK/stop" ]]; do
      # on failure keep the status AND the body: HAProxy, Envoy and curl each word their errors differently
      code="$(curl -sS -o "$WORK/body" -w '%{http_code}' --max-time 3 --cacert "$ROOT_CRT" --resolve "app.pki.lab:443:$VM_IP" https://app.pki.lab/get 2>"$WORK/err")"
      if [[ "$code" == 200 ]]; then echo . >> "$WORK/ok"
      else echo "$(date -u +%T) HTTP $code $(head -c 100 "$WORK/err") $(tr -s '\r\n ' ' ' < "$WORK/body" | head -c 140)" >> "$WORK/fail"; fi
      sleep 0.3
    done ) &
  LOOP_PID=$!
}
loop_stop() { # loop_stop LABEL: prints the result and checks it
  touch "$WORK/stop"; wait "$LOOP_PID" 2>/dev/null; LOOP_PID=""; rm -f "$WORK/stop"
  local okc badc; okc="$(wc -l < "$WORK/ok")"; badc="$(wc -l < "$WORK/fail")"
  sed "s/^/    ${RED}failed at /;s/\$/${R}/" "$WORK/fail" | head -5
  # mesh hop client -> web, after the restarts (the client pod itself was restarted)
  local m; m="$(kubectl -n app exec deploy/client -c curl -- curl -s -o /dev/null -w '%{http_code}' http://web.app:8080/get 2>&1)"
  ok=0; [[ "$badc" == 0 && "$okc" -gt 0 && "$m" == 200 ]] && ok=1
  check "$ok" "$1: $okc requests through LB -> gateway -> web, $badc failed; client -> web afterwards: HTTP $m"
}
# ---- rolling restarts, one Deployment after the other, each waits for its rollout
roll() {
  local d
  for d in "$@"; do
    kubectl -n "${d%/*}" rollout restart "deploy/${d#*/}" >/dev/null
    kubectl -n "${d%/*}" rollout status "deploy/${d#*/}" --timeout=180s >/dev/null || info "${RED}rollout $d did not finish${R}"
  done
}
roll_mesh() { info "${DIM}rolling restart: istio-ingressgateway, web, secure, client (new certs, new anchors)${R}"; roll istio-system/istio-ingressgateway app/web app/secure app/client; }
# ---- the mesh anchor (what istio-csr pins and Istio distributes as root-cert.pem)
set_anchor() { # set_anchor FILE...: the bundle, in this order
  cat "$@" > "$WORK/anchor.pem"
  kubectl -n istio-system create secret generic istio-root-ca --from-file=ca.pem="$WORK/anchor.pem" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  roll istio-system/cert-manager-istio-csr
  local want have=""; want="$(fprs < "$WORK/anchor.pem")"
  for _ in $(seq 1 30); do have="$(kubectl -n app get cm istio-ca-root-cert -o jsonpath='{.data.root-cert\.pem}' | fprs)"; [[ "$have" == "$want" ]] && break; sleep 2; done
  ok=0; [[ "$have" == "$want" ]] && ok=1
  check "$ok" "anchor bundle = $(for f in "$@"; do openssl x509 -in "$f" -noout -subject -nameopt multiline | awk -F'= ' '/commonName/{printf "%s + ", $2}'; done | sed 's/ + $//') (istio-csr pins it, ConfigMap istio-ca-root-cert follows)"
}
# ---- the signing intermediate (the ClusterIssuer mesh-ca's Secret), then istiod's and istio-csr's own certs
set_issuer() { # set_issuer PREFIX
  kubectl -n cert-manager create secret generic mesh-ca \
    --from-file=tls.crt="$1.crt" --from-file=tls.key="$1.key" --from-file=ca.crt="$ROOT_CRT" \
    --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  kubectl wait --for=condition=Ready clusterissuer/mesh-ca --timeout=60s >/dev/null
  kubectl -n istio-system delete secret istiod-tls >/dev/null   # cert-manager re-issues istiod's cert from the new issuer
  for _ in $(seq 1 30); do kubectl -n istio-system get secret istiod-tls >/dev/null 2>&1 && break; sleep 2; done
  roll istio-system/cert-manager-istio-csr istio-system/istiod
  local i; i="$(kubectl -n istio-system get secret istiod-tls -o jsonpath='{.data.tls\.crt}' | base64 -d | cn_of)"
  ok=0; [[ "$i" == "$(openssl x509 -in "$1.crt" -noout -subject -nameopt multiline | awk -F'= ' '/commonName/{print $2}')" ]] && ok=1
  check "$ok" "issuer mesh-ca now signs with $i (istiod's serving cert re-issued, istio-csr restarted)"
}
web_issuer() { local p; p="$(kubectl -n app get pod -l app=web -o jsonpath='{.items[0].metadata.name}')"
  istioctl proxy-config secret "$p" -n app -o json | python3 -c '
import json,sys,base64
for s in json.load(sys.stdin)["dynamicActiveSecrets"]:
    t=s["secret"]
    if "tlsCertificate" in t: sys.stdout.buffer.write(base64.b64decode(t["tlsCertificate"]["certificateChain"]["inlineBytes"]))' | cn_of; }
# forged NAME CA-PREFIX: a SPIFFE client cert for app/client, signed on the laptop -> legacy/openssl tries STRICT web
forged() {
  openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout "$WORK/f.key" -subj "/CN=$1" -out "$WORK/f.csr" 2>/dev/null
  printf 'basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=clientAuth\nsubjectAltName=URI:spiffe://pki.lab/ns/app/sa/client\n' > "$WORK/f.ext"
  openssl x509 -req -in "$WORK/f.csr" -CA "$2.crt" -CAkey "$2.key" -days 1 -extfile "$WORK/f.ext" -out "$WORK/f.crt" 2>/dev/null
  kubectl -n legacy exec deploy/openssl -- mkdir -p /tmp/forged
  kubectl -n legacy exec -i deploy/openssl -- sh -c 'cat > /tmp/forged/f.crt' < "$WORK/f.crt"
  kubectl -n legacy exec -i deploy/openssl -- sh -c 'cat > /tmp/forged/f.key' < "$WORK/f.key"
  kubectl -n legacy exec -i deploy/openssl -- sh -c 'cat > /tmp/forged/i.pem' < "$2.crt"
  kubectl -n legacy exec deploy/openssl -- sh -c 'printf "GET /get HTTP/1.1\r\nHost: web\r\nConnection: close\r\n\r\n" | timeout 8 openssl s_client -quiet -connect web.app:8080 -cert /tmp/forged/f.crt -cert_chain /tmp/forged/i.pem -key /tmp/forged/f.key 2>&1; rm -rf /tmp/forged' 2>&1 \
    | grep -o -m1 -E 'HTTP/1.1 [0-9]+|alert [a-z ]+' | head -1
}

# ===========================================================================
step "Renewal 1/3: ACME at the load balancer (lego + systemd timer, 10-minute certs)" \
  "lego renews at about half the lifetime; the deploy hook swaps the cert into the running HAProxy."
why "short-lived certs only work if renewal is boring: automatic, frequent, and visible in the logs."
show_cmd "vm: journalctl -t lego-deploy --since -40min"
vm sudo journalctl -t lego-deploy --since -40min -o short-iso --no-pager | grep deployed | tail -6 | sed -E 's/^([^ ]+) .*serial=([0-9A-F]+).*/    \1  serial \2/'
n="$(vm sudo journalctl -t lego-deploy --since -40min -o cat --no-pager | grep -c deployed)"
last="$(vm sudo journalctl -t lego-deploy -n 20 -o cat --no-pager | grep deployed | tail -1 | sed -E 's/.*serial=([0-9A-Fa-f]+).*/\1/' | nz)"
srv="$(served_serial "$VM_IP:443" app.pki.lab)"
info "HAProxy serves serial $srv"
ok=0; (( n >= 2 )) && [[ "$srv" == "$last" ]] && ok=1
check "$ok" "$n renewals deployed in the last 40 minutes; HAProxy serves the newest one"

step "Renewal 2/3: cert-manager (gateway cert gw.pki.lab: 24 h, renewBefore 8 h)" \
  "We force a renewal now (what 'cmctl renew' does: set the Issuing condition). The gateway reloads it through SDS."
why "renewBefore is the safety margin: if issuance fails, there are still hours to fix it before anything expires."
kubectl -n istio-system get certificate gw-pki-lab -o jsonpath='{"    notBefore   "}{.status.notBefore}{"\n    notAfter    "}{.status.notAfter}{"\n    renewalTime "}{.status.renewalTime}{"\n    revision    "}{.status.revision}{"\n"}'
rev0="$(kubectl -n istio-system get certificate gw-pki-lab -o jsonpath='{.status.revision}')"
gw0="$(served_serial "$BRIDGE_IP:443" gw.pki.lab)"
show_cmd "kubectl patch certificate gw-pki-lab --subresource=status   (add condition Issuing=True, reason ManuallyTriggered)"
kubectl -n istio-system patch certificate gw-pki-lab --subresource=status --type=json -p '[{"op":"add","path":"/status/conditions/-","value":{"type":"Issuing","status":"True","reason":"ManuallyTriggered","message":"demo-lifecycle"}}]' >/dev/null
rev1="$rev0"; for _ in $(seq 1 30); do rev1="$(kubectl -n istio-system get certificate gw-pki-lab -o jsonpath='{.status.revision}')"; [[ "$rev1" != "$rev0" ]] && break; sleep 2; done
gw1="$gw0"; for _ in $(seq 1 30); do gw1="$(served_serial "$BRIDGE_IP:443" gw.pki.lab)"; [[ -n "$gw1" && "$gw1" != "$gw0" ]] && break; sleep 2; done
info "revision $rev0 -> $rev1; the gateway served serial ${gw0:0:16}… and now serves ${gw1:0:16}…"
ok=0; [[ "$rev1" != "$rev0" && -n "$gw1" && "$gw1" != "$gw0" ]] && ok=1
check "$ok" "new cert issued AND served by the gateway, without a restart (SDS)"
code="$(curl -sS -o /dev/null -w '%{http_code}' --cacert "$ROOT_CRT" --resolve "app.pki.lab:443:$VM_IP" https://app.pki.lab/get 2>&1)"
ok=0; [[ "$code" == 200 ]] && ok=1; check "$ok" "the LB accepts the new gateway cert (same CA, same name): HTTP $code"

step "Renewal 3/3: Istio workload certs (istio-csr: 1 h)" \
  "The istio-agent in every sidecar renews at half the lifetime (SECRET_GRACE_PERIOD_RATIO 0.5), with no restart."
why "nobody touches these certs: that is why 1 hour is fine, and why the mesh needs no revocation."
istioctl proxy-config secret deploy/web -n app 2>/dev/null | sed -n '1,2p' | sed 's/^/    /'
show_cmd "kubectl -n istio-system logs deploy/istio-ingressgateway | grep 'generated new workload certificate'"
kubectl -n istio-system logs deploy/istio-ingressgateway --tail=-1 2>/dev/null | grep 'generated new workload certificate' | tail -3 \
  | sed -E 's/^([^ \t]+).*ttl=([^ ]+).*/    \1  ttl=\2/'
ok=0; kubectl -n istio-system logs deploy/istio-ingressgateway --tail=-1 2>/dev/null | grep -q 'generated new workload certificate' && ok=1
check "$ok" "the agent logs each new workload cert and its ttl (renewal is due at ttl/2)"

# ===========================================================================
step "Revocation with step-ca: revoke the LB's current edge cert" \
  "lego asks step-ca (ACME revokeCert, reason 4 'superseded'). step-ca publishes a new CRL at https://ca.pki.lab:9000/crl."
why "revocation is a promise by the CA. Whether it protects anyone depends only on the CLIENT checking it."
vm sudo systemctl stop lego-renew.timer
sleep 2
s0="$(served_serial "$VM_IP:443" app.pki.lab)"
openssl s_client -connect "$VM_IP:443" -servername app.pki.lab -showcerts </dev/null 2>/dev/null | awk '/BEGIN CERT/{n++} n==1{print > "'"$WORK"'/leaf.pem"} /END CERT/&&n==1{n++}'
info "served serial: $s0"
show_cmd "vm: lego certificates revoke --cert.name app.pki.lab --reason 4"
vm sudo bash -c 'set -a; . /etc/lego/lego.env; set +a; lego certificates revoke --cert.name app.pki.lab --reason 4' 2>&1 | grep -iE 'revok|error' | sed 's/^/    /' | cut -c1-160
for _ in $(seq 1 10); do
  curl -sS --cacert "$ROOT_CRT" --resolve "ca.pki.lab:9000:$BRIDGE_IP" https://ca.pki.lab:9000/crl -o "$WORK/crl.der"
  openssl crl -inform DER -in "$WORK/crl.der" -out "$WORK/crl.pem" 2>/dev/null
  openssl crl -in "$WORK/crl.pem" -noout -text | grep -A0 'Serial Number' | awk '{print $3}' | nz > "$WORK/revoked"
  grep -qx "$s0" "$WORK/revoked" && break; sleep 2
done
info "CRL $(openssl crl -in "$WORK/crl.pem" -noout -crlnumber 2>/dev/null), $(wc -l < "$WORK/revoked") revoked serial(s)"
ok=0; grep -qx "$s0" "$WORK/revoked" && ok=1; check "$ok" "the CRL lists serial ${s0:0:16}…"
out="$(curl -sS --cacert "$ROOT_CRT" --resolve "app.pki.lab:443:$VM_IP" https://app.pki.lab/lb 2>&1)"
info "curl without a CRL:  $out"
ok=0; [[ "$out" == pki-lb:* ]] && ok=1; check "$ok" "curl still ACCEPTS the revoked cert: it never asks (no CRL, no OCSP)"
# curl --crlfile needs a CRL for every CA in the chain it checks; give it the Edge CA's CRL
out="$(curl -sS --cacert "$ROOT_CRT" --crlfile "$WORK/crl.pem" --resolve "app.pki.lab:443:$VM_IP" https://app.pki.lab/lb 2>&1)"
info "curl --crlfile:      $(head -1 <<<"$out")"
ok=0; [[ "$out" == *revoked* ]] && ok=1; check "$ok" "only a client that is GIVEN the CRL refuses it"
expect_fail "openssl verify -crl_check: certificate revoked" 'certificate revoked' \
  openssl verify -crl_check -CAfile "$ROOT_CRT" -untrusted "$LAB_ROOT/pki/edge/edge.crt" -CRLfile "$WORK/crl.pem" "$WORK/leaf.pem"
show_cmd "vm: systemctl start lego-renew.service   (the revoked cert was archived: lego orders a new one)"
vm sudo systemctl start lego-renew.service
vm sudo systemctl start lego-renew.timer
s1=""; for _ in $(seq 1 20); do s1="$(served_serial "$VM_IP:443" app.pki.lab)"; [[ -n "$s1" && "$s1" != "$s0" ]] && break; sleep 2; done
ok=0; [[ -n "$s1" && "$s1" != "$s0" ]] && ! grep -qx "$s1" "$WORK/revoked" && ok=1
check "$ok" "a fresh cert is served (${s1:0:16}…), not on the CRL; the 10-minute lifetime caps the risk anyway"

# ===========================================================================
anchor_now="$(kubectl -n app get cm istio-ca-root-cert -o jsonpath='{.data.root-cert\.pem}' | fprs)"
step "Fix the phase 5 finding: the mesh trusts ONLY the Mesh CA" \
  "Today the mesh anchor is $( [[ "$anchor_now" == "$(fpr -in "$G1.crt")" ]] && echo "already Mesh CA G1" || echo "Root R1" ). A cert from the Internal CA with a SPIFFE URI is a mesh identity while it is R1." \
  "The switch: istio-csr's pinned root = mesh.crt, then a rolling restart. All current certs come from G1, so no overlap is needed."
why "the narrowest anchor that still works: the mesh only needs to trust the CA that issues mesh identities."
info "forged app/client cert from the INTERNAL CA, before: $(forged forged-int "$LAB_ROOT/pki/internal/internal")"
if [[ "$anchor_now" != "$(fpr -in "$G1.crt")" ]]; then
  loop_start
  set_anchor "$G1.crt"
  roll_mesh
  loop_stop "narrow the anchor"
else
  check 1 "anchor is already Mesh CA G1 (a previous run fixed it; MESH_ANCHOR=root make istio-csr resets it)"
fi
r="$(forged forged-int "$LAB_ROOT/pki/internal/internal")"; info "the same forged cert, after: $r"
ok=0; [[ "$r" == *"unknown ca"* ]] && ok=1; check "$ok" "Internal CA cert with spiffe://pki.lab/ns/app/sa/client: refused by STRICT ('unknown ca')"

if [[ "$SKIP_ROTATION" == 1 ]]; then summary; exit; fi

# ===========================================================================
step "Rotate the mesh intermediate G1 -> G2: a mini ceremony first" \
  "New key, new cert 'PKI Lab Mesh CA G2', same profile mesh_ca, signed by the offline root (the passphrase opens it once)."
why "intermediates expire, and keys may leak: rotation must be a routine, not an emergency."
if [[ ! -f "$G2.crt" ]] || ! openssl verify -CAfile "$ROOT_CRT" "$G2.crt" >/dev/null 2>&1; then
  mkdir -p "$(dirname "$G2")"; chmod 700 "$(dirname "$G2")"
  [[ -f "$G2.key" ]] || ( umask 077; openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$G2.key" )
  openssl req -new -key "$G2.key" -subj "/O=PKI Lab/OU=mesh/CN=PKI Lab Mesh CA G2" -out "$WORK/g2.csr"
  openssl x509 -req -in "$WORK/g2.csr" -CA "$ROOT_CRT" -CAkey "$ROOT_KEY" -passin "file:$ROOT_PASS" \
    -set_serial "0x$(openssl rand -hex 16)" -days 365 -sha384 -extfile "$CNF" -extensions mesh_ca -out "$G2.crt" 2>"$WORK/err" \
    || { cat "$WORK/err"; die "signing Mesh CA G2 failed"; }
  info "${GREEN}signed${R} pki/mesh-g2/mesh-g2.crt (key pki/mesh-g2/mesh-g2.key, gitignored)"
fi
openssl x509 -in "$G2.crt" -noout -subject -issuer -enddate -ext nameConstraints | sed 's/^/    /'
expect_ok "Mesh CA G2 chains to Root R1 and keeps the mesh name constraints" x509check -roots "$ROOT_CRT" -usage any "$G2.crt"

rotate() { # rotate FROM TO LABEL: the three-step rotation with an overlapping anchor bundle
  local from="$1" to="$2" label="$3" i
  info "${B}a) overlap: trust BOTH, still sign with the old one${R}"
  loop_start; set_anchor "$from.crt" "$to.crt"; roll_mesh; loop_stop "$label a) anchor = old + new"
  info "${B}b) switch the signer: new certs come from the new CA; old certs are still trusted${R}"
  loop_start; set_issuer "$to"; roll_mesh; loop_stop "$label b) issuer = new"
  i="$(web_issuer)"; ok=0; [[ "$i" == "$(openssl x509 -in "$to.crt" -noout -subject -nameopt multiline | awk -F'= ' '/commonName/{print $2}')" ]] && ok=1
  check "$ok" "web's workload cert is now issued by $i"
  info "${B}c) retire the old CA: trust only the new one${R}"
  loop_start; set_anchor "$to.crt"; roll_mesh; loop_stop "$label c) anchor = new only"
  local r; r="$(forged retired "$from")"
  ok=0; [[ "$r" == *"unknown ca"* ]] && ok=1
  check "$ok" "a cert signed by the RETIRED intermediate is refused: $r"
}

step "Rotate G1 -> G2 with traffic running: overlap, switch, retire" \
  "Three rounds, each one: change the anchor or the signer, then a rolling restart (gateway, web, secure, client)."
why "the order is the whole trick: trust before you sign, stop signing before you stop trusting."
rotate "$G1" "$G2" "G1->G2"

if [[ "$ROTATE_BACK" == 1 ]]; then
  step "Rotate back G2 -> G1 (the lab's files and make istio-csr expect G1)" \
    "The same three steps. ROTATE_BACK=0 skips this."
  why "a rotation you cannot repeat is not a procedure. Twice in a row proves it."
  rotate "$G2" "$G1" "G2->G1"
fi

summary
