#!/usr/bin/env bash
# Phase 6: crossing boundaries. Doc: doc/06-crossing-boundaries.md
#   flow 2  LB -> gateway: re-encrypt with mutual TLS (Gateway tls.mode MUTUAL), and TLS passthrough (pt.pki.lab)
#   flow 4  out-of-mesh pod -> mesh app: through the gateway with a cert-manager client cert
#   flow 5  mesh app -> external service ext.pki.lab: TLS origination (DestinationRule MUTUAL)
#
#   make flows          (AUTO=1: no pauses)
#
# Idempotent. Needs phases 3-5 (make edge, cluster, certmanager, istio). Only touches the pki-lab
# cluster and the VM pki-lb. Private keys pass through build/vm-push/ (gitignored) and are deleted at once.
set -uo pipefail
. "$(dirname "$0")/lib.sh"

export KUBECONFIG="$LAB_ROOT/.kube/config"
VM="${VM:-pki-lb}"
ROOT_CRT="$LAB_ROOT/pki/root/root.crt"
INT_CRT="$LAB_ROOT/pki/internal/internal.crt"
K="$LAB_ROOT/k8s"
PUSH="$LAB_ROOT/build/vm-push"   # multipass (snap) can only read files under $HOME, not /tmp

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pki-flows.XXXXXX")"
cleanup() { rm -rf "$WORK" "$PUSH"; }
trap cleanup EXIT INT TERM

vm() { timeout 300 multipass exec "$VM" -- "$@" </dev/null | cat; return "${PIPESTATUS[0]}"; }
fpr() { openssl x509 -noout -fingerprint -sha256 "$@" | cut -d= -f2; }
serial() { openssl x509 -noout -serial "$@" | cut -d= -f2; }
secret_file() { kubectl -n "$1" get secret "$2" -o jsonpath="{.data.${3//./\\.}}" | base64 -d; }
apply_retry() { for _ in $(seq 1 10); do kubectl apply -f "$1" >/dev/null 2>"$WORK/apply.err" && return 0; sleep 3; done; cat "$WORK/apply.err"; return 1; }

echo "${B}PKI lab: phase 6, crossing boundaries${R}"

# ---------------------------------------------------------------------------
step "Preflight"
[[ -f "$LAB_ROOT/build/edge.env" ]] || die "run 'make edge' first"
. "$LAB_ROOT/build/edge.env"
kubectl -n istio-system get deploy istiod >/dev/null 2>&1 || die "run 'make istio' first"
kubectl get clusterissuer internal-ca >/dev/null 2>&1 || die "run 'make certmanager' first"
[[ "$(multipass info "$VM" --format json 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin)["info"]["'"$VM"'"]["state"])' 2>/dev/null)" == Running ]] \
  || die "VM $VM is not running: run 'make edge'"
info "VM_IP=$VM_IP  BRIDGE_IP=$BRIDGE_IP (gw.pki.lab)"

# ---------------------------------------------------------------------------
step "Certificates from the Internal CA, one per boundary" \
  "lb-client + ext-pki-lab (for the VM), pt-pki-lab (passthrough backend), ext-client (mesh egress), legacy-client (out-of-mesh pod)."
why "every hop that leaves the mesh needs a cert the OTHER side can check. The usages are explicit: client OR server."
apply_retry "$K/flows/certs.yaml" || die "certificates not applied"
for c in pki-edge/lb-client pki-edge/ext-pki-lab app/pt-pki-lab app/ext-client legacy/legacy-client; do
  kubectl -n "${c%/*}" wait --for=condition=Ready "certificate/${c#*/}" --timeout=90s >/dev/null 2>&1
  secret_file "${c%/*}" "${c#*/}" tls.crt > "$WORK/${c#*/}.crt" 2>/dev/null
  eku="$(openssl x509 -in "$WORK/${c#*/}.crt" -noout -ext extendedKeyUsage 2>/dev/null | tail -1 | xargs)"
  san="$(openssl x509 -in "$WORK/${c#*/}.crt" -noout -ext subjectAltName 2>/dev/null | tail -1 | xargs)"
  ok=0; [[ -n "$eku" ]] && x509check -roots "$ROOT_CRT" -usage any "$WORK/${c#*/}.crt" >/dev/null 2>&1 && ok=1
  check "$ok" "$(printf '%-22s %-34s %s' "$c" "$san" "$eku")"
done

# ---------------------------------------------------------------------------
step "The gateway's client CA: the Internal CA, and ONLY the Internal CA" \
  "Secret gw-pki-lab-tls-cacert (ca.crt = internal.crt). Istio prefers it over the ca.crt inside gw-pki-lab-tls."
why "gw-pki-lab-tls's own ca.crt is the ROOT (cert-manager puts the issuer's root there): as a client CA it would let every CA under the root in."
kubectl -n istio-system create secret generic gw-pki-lab-tls-cacert --from-file=ca.crt="$INT_CRT" \
  --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n app create secret generic ext-client-cacert --from-file=ca.crt="$INT_CRT" \
  --dry-run=client -o yaml | kubectl apply -f - >/dev/null
a="$(secret_file istio-system gw-pki-lab-tls ca.crt | fpr)"; b="$(secret_file istio-system gw-pki-lab-tls-cacert ca.crt | fpr)"
info "gw-pki-lab-tls        ca.crt = $(secret_file istio-system gw-pki-lab-tls ca.crt | openssl x509 -noout -subject | sed 's/subject=//')"
info "gw-pki-lab-tls-cacert ca.crt = $(secret_file istio-system gw-pki-lab-tls-cacert ca.crt | openssl x509 -noout -subject | sed 's/subject=//')"
ok=0; [[ "$a" == "$(fpr -in "$ROOT_CRT")" && "$b" == "$(fpr -in "$INT_CRT")" ]] && ok=1
check "$ok" "main Secret carries the root; the -cacert Secret narrows the client CA to the Internal CA"
ok=0; [[ "$(secret_file app ext-client-cacert ca.crt | fpr)" == "$(fpr -in "$INT_CRT")" ]] && ok=1
check "$ok" "app/ext-client-cacert: the mesh checks ext.pki.lab against the Internal CA only"

# ---------------------------------------------------------------------------
step "Gateway: MUTUAL for gw.pki.lab, PASSTHROUGH for pt.pki.lab; backend app/secure" \
  "k8s/flows/gateway-mutual.yaml replaces the phase 5 SIMPLE gateway. Allowed client names: lb.pki.lab, curl.legacy.svc.cluster.local."
why "MUTUAL: the gateway only talks to callers that prove who they are. PASSTHROUGH: the gateway routes on SNI and never decrypts."
apply_retry "$K/flows/gateway-mutual.yaml" || die "gateway not applied"
kubectl apply -f "$K/apps/apps.yaml" >/dev/null   # legacy/curl now mounts legacy-client + pki-lab-roots
expect_ok "app/secure (passthrough backend, own TLS) is running" kubectl -n app rollout status deploy/secure --timeout=180s
expect_ok "legacy/curl rolled out with its new mounts" kubectl -n legacy rollout status deploy/curl --timeout=180s
ok=0; [[ "$(kubectl -n istio-system get gateway pki-gw -o jsonpath='{.spec.servers[0].tls.mode}/{.spec.servers[1].tls.mode}')" == MUTUAL/PASSTHROUGH ]] && ok=1
check "$ok" "Gateway pki-gw: MUTUAL + PASSTHROUGH"
for _ in $(seq 1 30); do kubectl -n legacy exec deploy/curl -- test -s /certs/tls.crt 2>/dev/null && break; sleep 2; done
ok=0; kubectl -n legacy exec deploy/curl -- test -s /certs/tls.key 2>/dev/null && kubectl -n legacy exec deploy/curl -- test -s /trust/root.crt 2>/dev/null && ok=1
check "$ok" "legacy/curl has its client cert (/certs) and our root (/trust) mounted"

# ---------------------------------------------------------------------------
step "The VM: HAProxy config and certificates from the cluster" \
  "lb-client and ext-pki-lab are copied out of their Secrets and swapped in through the runtime API (haproxy-push-cert)."
why "the VM is outside the cluster: cert-manager renews the Secret, but somebody must CARRY the cert to the VM. Here: this script."
mkdir -p "$PUSH"; chmod 700 "$PUSH"
cp "$LAB_ROOT/vm/haproxy.cfg" "$LAB_ROOT/vm/haproxy-push-cert" "$PUSH/"
for s in lb-client ext-pki-lab; do
  secret_file pki-edge "$s" tls.crt > "$PUSH/$s.crt"
  ( umask 077; secret_file pki-edge "$s" tls.key > "$PUSH/$s.key" )
done
vm sudo rm -rf /tmp/pki-flows; vm mkdir -p /tmp/pki-flows; vm chmod 700 /tmp/pki-flows
for f in "$PUSH"/*; do timeout 120 multipass transfer "$f" "$VM:/tmp/pki-flows/" || die "transfer $(basename "$f") failed"; done
rm -rf "$PUSH"
vm sudo install -m 755 /tmp/pki-flows/haproxy-push-cert /usr/local/bin/haproxy-push-cert
vm sudo haproxy-push-cert /etc/haproxy/pki/lb-client.pem /tmp/pki-flows/lb-client.crt /tmp/pki-flows/lb-client.key | sed 's/^/  /'
vm sudo haproxy-push-cert /etc/haproxy/certs/ext.pki.lab.pem /tmp/pki-flows/ext-pki-lab.crt /tmp/pki-flows/ext-pki-lab.key | sed 's/^/  /'
if ! vm sudo cmp -s /tmp/pki-flows/haproxy.cfg /etc/haproxy/haproxy.cfg; then
  vm sudo install -m 644 /tmp/pki-flows/haproxy.cfg /etc/haproxy/haproxy.cfg
  vm sudo haproxy -c -q -f /etc/haproxy/haproxy.cfg || die "haproxy.cfg invalid"
  vm sudo systemctl reload haproxy
  info "haproxy.cfg updated and reloaded"
fi
vm sudo rm -rf /tmp/pki-flows
for s in lb-client:/etc/haproxy/pki/lb-client.pem ext-pki-lab:/etc/haproxy/certs/ext.pki.lab.pem; do
  want="$(serial -in "$WORK/${s%%:*}.crt")"
  have="$(vm sudo sh -c "echo 'show ssl cert ${s#*:}' | socat - UNIX-CONNECT:/run/haproxy/admin.sock" | awk -F': ' '/^Serial:/{print $2; exit}')"
  ok=0; [[ -n "$want" && "${have^^}" == "${want^^}" ]] && ok=1
  check "$ok" "HAProxy runs ${s%%:*} serial ${want:0:16}… (runtime API: show ssl cert)"
done

# ---------------------------------------------------------------------------
step "Mesh egress: ServiceEntry + DestinationRule for ext.pki.lab" \
  "The app calls http://ext.pki.lab/; its sidecar originates mutual TLS to the VM (:8443) with Secret ext-client."
why "the app does no TLS at all, and still nothing leaves the pod in clear text. The sidecar holds the client key, not the app."
apply_retry "$K/flows/egress.yaml" || die "egress not applied"
check 1 "ServiceEntry + DestinationRule (MUTUAL, credentialName ext-client, workloadSelector app=client) applied"
ok=0; [[ "$(kubectl auth can-i list secrets -n app --as=system:serviceaccount:app:client)" == yes ]] && ok=1
check "$ok" "finding: app/client may now LIST every Secret in app (istiod requires it for a sidecar credentialName)"

# ---------------------------------------------------------------------------
step "Checks: the four flows end to end"
why "a config that applies is not a flow that works: each check sends a real request through every hop."
RES=(--resolve "app.pki.lab:443:$VM_IP" --resolve "pt.pki.lab:443:$VM_IP" --resolve "gw.pki.lab:443:$BRIDGE_IP")
code=""; for _ in $(seq 1 20); do
  code="$(curl -sS -o "$WORK/app.json" -w '%{http_code}' --cacert "$ROOT_CRT" "${RES[@]}" https://app.pki.lab/headers 2>&1)"; [[ "$code" == 200 ]] && break; sleep 2; done
ok=0; [[ "$code" == 200 ]] && ok=1; check "$ok" "flow 2 re-encrypt: laptop -> LB (edge cert) -> gateway (MUTUAL, lb.pki.lab) -> web: HTTP $code"
x="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["headers"].get("X-Forwarded-Client-Cert",[""])[0])' "$WORK/app.json" 2>/dev/null)"
info "${DIM}XFCC at web: ${x:0:200}${R}"
out="$(curl -sS -o /dev/null -w '%{http_code}' --cacert "$ROOT_CRT" "${RES[@]}" https://gw.pki.lab/get 2>&1)"
ok=0; [[ "$out" != 200 ]] && ok=1; check "$ok" "laptop -> gateway directly, no client cert: refused (${out//$'\n'/ })"
code=""; for _ in $(seq 1 20); do
  code="$(curl -sS -o /dev/null -w '%{http_code}' --cacert "$ROOT_CRT" "${RES[@]}" https://pt.pki.lab/get 2>&1)"; [[ "$code" == 200 ]] && break; sleep 2; done
ok=0; [[ "$code" == 200 ]] && ok=1; check "$ok" "flow 2 passthrough: laptop -> LB (SNI only) -> gateway (SNI only) -> app/secure: HTTP $code"
iss="$(openssl s_client -connect "$VM_IP:443" -servername pt.pki.lab </dev/null 2>/dev/null | openssl x509 -noout -issuer 2>/dev/null)"
ok=0; grep -q 'Internal CA G1' <<<"$iss" && ok=1; check "$ok" "pt.pki.lab cert seen at the LB's address is the POD's cert (Internal CA), not the edge cert"
code="$(kubectl -n legacy exec deploy/curl -- curl -sS -o /dev/null -w '%{http_code}' --cacert /trust/root.crt --cert /certs/tls.crt --key /certs/tls.key \
  --connect-to gw.pki.lab:443:istio-ingressgateway.istio-system.svc:443 https://gw.pki.lab/get 2>&1)"
ok=0; [[ "$code" == 200 ]] && ok=1; check "$ok" "flow 4 right fix: legacy/curl (no sidecar) -> gateway with its cert-manager client cert -> web: HTTP $code"
out=""; for _ in $(seq 1 40); do
  out="$(kubectl -n app exec deploy/client -c curl -- curl -sS --max-time 5 http://ext.pki.lab/ 2>&1)"; [[ "$out" == *hello* ]] && break; sleep 3; done
info "${DIM}$out${R}"
ok=0; [[ "$out" == *"hello client CN=client.app.svc.cluster.local"* ]] && ok=1
check "$ok" "flow 5 egress: app/client -> sidecar (mTLS origination) -> ext.pki.lab on the VM, client cert accepted"

summary
