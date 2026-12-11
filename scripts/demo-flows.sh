#!/usr/bin/env bash
# Demo: crossing boundaries (phase 6). Doc: doc/06-crossing-boundaries.md
#
#   make demo-flows          press Enter between steps
#   make demo-flows AUTO=1   run straight through
#
# Changes it makes for a moment, and always undoes (also on Ctrl-C):
#   - deletes Secret istio-system/gw-pki-lab-tls-cacert (step 3), then recreates it
#   - adds PeerAuthentication app/web-permissive (step 5), then deletes it
#   - deletes DestinationRule app/ext-pki-lab (step 6), then re-applies it
# Throwaway client certs are signed on the laptop with the CA keys in ./pki and deleted at the end.
set -uo pipefail
. "$(dirname "$0")/lib.sh"

export KUBECONFIG="$LAB_ROOT/.kube/config"
ROOT_CRT="$LAB_ROOT/pki/root/root.crt"
INT_CRT="$LAB_ROOT/pki/internal/internal.crt"
K="$LAB_ROOT/k8s"
[[ -f "$LAB_ROOT/build/edge.env" ]] || die "run 'make edge' first"
. "$LAB_ROOT/build/edge.env"
kubectl -n istio-system get secret gw-pki-lab-tls-cacert >/dev/null 2>&1 || die "run 'make flows' first"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pki-demo-flows.XXXXXX")"
restore() {
  kubectl -n istio-system create secret generic gw-pki-lab-tls-cacert --from-file=ca.crt="$INT_CRT" \
    --dry-run=client -o yaml | kubectl apply -f - >/dev/null 2>&1
  kubectl -n app delete peerauthentication web-permissive --ignore-not-found >/dev/null 2>&1
  kubectl apply -f "$K/flows/egress.yaml" >/dev/null 2>&1
}
cleanup() { restore; rm -rf "$WORK"; }
trap cleanup EXIT INT TERM

RES=(--resolve "app.pki.lab:443:$VM_IP" --resolve "pt.pki.lab:443:$VM_IP" --resolve "gw.pki.lab:443:$BRIDGE_IP")
# client CA SAN: a throwaway client cert, signed by pki/<ca> -> $WORK/<name>.crt/.key (chain included)
client() {
  openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout "$WORK/$1.key" -subj "/CN=$1" -out "$WORK/$1.csr" 2>/dev/null
  printf 'basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=clientAuth\nsubjectAltName=%s\n' "$3" > "$WORK/$1.ext"
  openssl x509 -req -in "$WORK/$1.csr" -CA "$LAB_ROOT/pki/$2/$2.crt" -CAkey "$LAB_ROOT/pki/$2/$2.key" -days 1 \
    -extfile "$WORK/$1.ext" -out "$WORK/$1.crt" 2>/dev/null
  cat "$LAB_ROOT/pki/$2/$2.crt" >> "$WORK/$1.crt"
}
# gw [curl args]: laptop -> gateway directly (gw.pki.lab on the host bridge); prints HTTP code or the error
gw() { curl -sS -o /dev/null -w '%{http_code}' --max-time 5 --cacert "$ROOT_CRT" "${RES[@]}" "$@" https://gw.pki.lab/get 2>&1 | tr '\n' ' '; }
short() { # the reason of the first error, e.g. "alert unknown ca" or "Connection reset by peer"
  local r; r="$(grep -o -m1 -E 'alert (certificate required|unknown ca|certificate unknown|bad certificate|handshake failure)|Connection reset by peer|Broken pipe' <<<"$1" | head -1)"
  echo "${r:-$(head -1 <<<"$1")}"; }
xfcc() { python3 -c 'import json,sys; print(json.load(sys.stdin)["headers"].get("X-Forwarded-Client-Cert",["(none)"])[0])' 2>/dev/null; }

# ---------------------------------------------------------------------------
step "Flow 2a: re-encrypt. Two TLS sessions, two different CAs" \
  "laptop --TLS(Edge CA cert app.pki.lab)--> HAProxy --mTLS(gateway: Internal CA gw.pki.lab, LB: client cert lb.pki.lab)--> gateway"
why "the LB decrypts, so it can route on paths and add headers. Then it must encrypt again, and prove who it is."
show_cmd "openssl s_client -connect $VM_IP:443 -servername app.pki.lab        # what the laptop sees"
openssl s_client -connect "$VM_IP:443" -servername app.pki.lab </dev/null 2>/dev/null | openssl x509 -noout -subject -issuer -ext subjectAltName | sed 's/^/    /'
show_cmd "vm: show ssl cert /etc/haproxy/pki/lb-client.pem                    # what the LB presents to the gateway"
timeout 60 multipass exec pki-lb -- sudo sh -c "echo 'show ssl cert /etc/haproxy/pki/lb-client.pem' | socat - UNIX-CONNECT:/run/haproxy/admin.sock" </dev/null \
  | grep -E '^(Serial|notAfter|Subject|Issuer|Subject Alternative Name):' | sed 's/^/    /'
curl -sS --cacert "$ROOT_CRT" "${RES[@]}" https://app.pki.lab/headers > "$WORK/app.json"
x="$(xfcc < "$WORK/app.json")"
python3 -c 'import sys,urllib.parse; c=urllib.parse.unquote(sys.argv[1].split("Cert=\"")[1].split("\"")[0]); open(sys.argv[2],"w").write(c)' "$x" "$WORK/xfcc.pem" 2>/dev/null
info "web receives X-Forwarded-Client-Cert with the LB's certificate inside (URL-encoded PEM):"
openssl x509 -in "$WORK/xfcc.pem" -noout -subject -issuer 2>/dev/null | sed 's/^/    /'
ok=0; openssl x509 -in "$WORK/xfcc.pem" -noout -subject 2>/dev/null | grep -q 'CN=lb.pki.lab' && ok=1
check "$ok" "the gateway verified the LB (lb.pki.lab, Internal CA) and forwarded its cert in XFCC"
xf="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["headers"].get("X-Forwarded-For",[""])[0])' "$WORK/app.json")"
info "X-Forwarded-For at web: $xf   (HAProxy added the laptop's address: it can, because it decrypts)"

# ---------------------------------------------------------------------------
step "Flow 2b: the gateway is MUTUAL. Who gets in?" \
  "Four callers, straight to the gateway (gw.pki.lab on the host bridge), each with a different client cert."
why "a chain to a trusted CA is necessary, not sufficient: the gateway also checks WHICH CA and WHICH name."
client mesh-forged mesh "URI:spiffe://pki.lab/ns/app/sa/client"
client other internal "DNS:other.pki.lab"
client lb-copy internal "DNS:lb.pki.lab"
client k8s-legacy kubernetes "DNS:curl.legacy.svc.cluster.local"
# steady state first: a previous run (or Ctrl-C) may have just recreated the -cacert Secret
for _ in $(seq 1 20); do [[ "$(gw --cert "$WORK/k8s-legacy.crt" --key "$WORK/k8s-legacy.key")" == *"unknown ca"* ]] && break; sleep 2; done
# curl may hit "Broken pipe" before it reads the TLS 1.3 alert; openssl s_client always shows the alert
out="$(printf 'GET /get HTTP/1.1\r\nHost: gw.pki.lab\r\n\r\n' | timeout 8 openssl s_client -quiet -connect "$BRIDGE_IP:443" -servername gw.pki.lab -CAfile "$ROOT_CRT" 2>&1)"
info "no client cert                         -> $(short "$out")"
ok=0; [[ "$out" == *"certificate required"* ]] && ok=1; check "$ok" "no client cert: TLS alert 116 'certificate required'"
out="$(gw --cert "$WORK/mesh-forged.crt" --key "$WORK/mesh-forged.key")"; info "Mesh CA cert (valid chain to OUR root) -> $(short "$out")"
ok=0; [[ "$out" == *"unknown ca"* ]] && ok=1; check "$ok" "Mesh CA client cert: 'unknown ca' (the client CA is the Internal CA only)"
out="$(gw --cert "$WORK/k8s-legacy.crt" --key "$WORK/k8s-legacy.key")"; info "Kubernetes CA, allowed name curl.legacy -> $(short "$out")"
ok=0; [[ "$out" == *"unknown ca"* ]] && ok=1; check "$ok" "Kubernetes CA cert with an ALLOWED name: 'unknown ca' (wrong CA)"
out="$(gw --cert "$WORK/other.crt" --key "$WORK/other.key")";  info "Internal CA, name other.pki.lab        -> $(short "$out")"
ok=0; [[ "$out" == *"certificate unknown"* ]] && ok=1; check "$ok" "right CA, wrong name: 'certificate unknown' (Gateway subjectAltNames allow-list)"
out="$(gw --cert "$WORK/lb-copy.crt" --key "$WORK/lb-copy.key")"; info "Internal CA, name lb.pki.lab           -> $out"
ok=0; [[ "$out" == 200 ]] && ok=1; check "$ok" "right CA, right name: HTTP 200"
info "${YELLOW}Note: anyone who can get an Internal CA cert NAMED lb.pki.lab is 'the LB'. The name is the identity;${R}"
info "${YELLOW}who may request that name (cert-manager approver-policy) is the real access control.${R}"

# ---------------------------------------------------------------------------
step "Flow 2c: why the separate -cacert Secret matters" \
  "cert-manager puts the ROOT into gw-pki-lab-tls's ca.crt. Without gw-pki-lab-tls-cacert, Istio uses that." \
  "We delete the -cacert Secret for a moment and try the Kubernetes CA cert (allowed name) and the Mesh CA cert again."
why "narrowest anchor: a client CA should trust only the CA that issues client certs, not everything under the root."
info "${DIM}The Kubernetes CA signs every CSR the API approves for signer kubernetes.io/kube-apiserver-client.${R}"
show_cmd "kubectl -n istio-system delete secret gw-pki-lab-tls-cacert"
kubectl -n istio-system delete secret gw-pki-lab-tls-cacert >/dev/null
out=""; for _ in $(seq 1 15); do out="$(gw --cert "$WORK/k8s-legacy.crt" --key "$WORK/k8s-legacy.key")"; [[ "$out" == 200 ]] && break; sleep 2; done
info "Kubernetes CA cert, client CA = root -> $out"
ok=0; [[ "$out" == 200 ]] && ok=1; check "$ok" "with the root as client CA, a KUBERNETES CA cert gets through the gateway: HTTP 200"
out="$(gw --cert "$WORK/mesh-forged.crt" --key "$WORK/mesh-forged.key")"
info "Mesh CA cert, client CA = root       -> $(short "$out")"
ok=0; [[ "$out" == *"certificate unknown"* ]] && ok=1
check "$ok" "the Mesh CA cert passes the chain now, and only the SAN allow-list stops it ('certificate unknown')"
show_cmd "kubectl -n istio-system create secret generic gw-pki-lab-tls-cacert --from-file=ca.crt=internal.crt"
restore
out=""; for _ in $(seq 1 15); do out="$(gw --cert "$WORK/k8s-legacy.crt" --key "$WORK/k8s-legacy.key")"; [[ "$out" == *"unknown ca"* ]] && break; sleep 2; done
ok=0; [[ "$out" == *"unknown ca"* ]] && ok=1; check "$ok" "restored: Kubernetes CA cert refused again ($(short "$out"))"

# ---------------------------------------------------------------------------
step "Flow 2d: TLS passthrough (pt.pki.lab)" \
  "HAProxy reads only the SNI in the ClientHello and forwards the bytes. The gateway does the same. app/secure terminates TLS."
why "end-to-end TLS to the pod: the LB holds no key for it. The price: the LB sees no HTTP, adds no headers, cannot route on paths."
for sni in app.pki.lab pt.pki.lab; do
  iss="$(openssl s_client -connect "$VM_IP:443" -servername "$sni" </dev/null 2>/dev/null | openssl x509 -noout -issuer -ext subjectAltName 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g')"
  info "same IP $VM_IP:443, SNI $(printf '%-12s' "$sni") -> $iss"
done
ok=0; openssl s_client -connect "$VM_IP:443" -servername pt.pki.lab </dev/null 2>/dev/null | openssl x509 -noout -issuer | grep -q 'Internal CA G1' && ok=1
check "$ok" "pt.pki.lab: the laptop sees the POD's cert (Internal CA), the LB never terminated it"
curl -sS --cacert "$ROOT_CRT" "${RES[@]}" https://pt.pki.lab/headers > "$WORK/pt.json"
h="$(python3 -c 'import json,sys; print(" ".join(sorted(json.load(open(sys.argv[1]))["headers"])))' "$WORK/pt.json")"
info "headers at app/secure: $h"
ok=0; [[ "$h" != *X-Forwarded-For* ]] && ok=1; check "$ok" "no X-Forwarded-For: in passthrough the LB cannot see or add HTTP headers"

# ---------------------------------------------------------------------------
step "Flow 4: a pod OUTSIDE the mesh calls a mesh app" \
  "legacy/curl has no sidecar. Direct: STRICT resets it. Right fix: through the gateway with a cert-manager client cert." \
  "Risky fix: PERMISSIVE on web's port 8080."
why "the right fix keeps mutual TLS and a verified name; PERMISSIVE turns off authentication for EVERY caller of that port."
out="$(kubectl -n legacy exec deploy/curl -- curl -sS --max-time 5 http://web.app:8080/get 2>&1)"
info "direct:                 $(grep -m1 'curl:' <<<"$out")"
ok=0; grep -Eq 'Connection reset by peer|Recv failure' <<<"$out" && ok=1; check "$ok" "direct call under STRICT: connection reset"
show_cmd "curl --cert /certs/tls.crt --key /certs/tls.key --cacert /trust/root.crt https://gw.pki.lab/headers  (inside legacy/curl)"
kubectl -n legacy exec deploy/curl -- curl -sS --max-time 5 --cacert /trust/root.crt --cert /certs/tls.crt --key /certs/tls.key \
  --connect-to gw.pki.lab:443:istio-ingressgateway.istio-system.svc:443 https://gw.pki.lab/headers > "$WORK/legacy.json" 2>&1
x="$(xfcc < "$WORK/legacy.json")"
python3 -c 'import sys,urllib.parse; c=urllib.parse.unquote(sys.argv[1].split("Cert=\"")[1].split("\"")[0]); open(sys.argv[2],"w").write(c)' "$x" "$WORK/xl.pem" 2>/dev/null
info "via gateway: caller cert in XFCC = $(openssl x509 -in "$WORK/xl.pem" -noout -subject 2>/dev/null)"
ok=0; openssl x509 -in "$WORK/xl.pem" -noout -subject 2>/dev/null | grep -q 'curl.legacy.svc.cluster.local' && ok=1
check "$ok" "right fix: via the gateway with its own client cert, and web still learns WHO called"
show_cmd "kubectl apply PeerAuthentication app/web-permissive   (selector app=web, portLevelMtls 8080: PERMISSIVE)"
kubectl apply -f - >/dev/null <<'EOF'
apiVersion: security.istio.io/v1
kind: PeerAuthentication
metadata: {name: web-permissive, namespace: app}
spec:
  selector: {matchLabels: {app: web}}
  mtls: {mode: STRICT}
  portLevelMtls:
    8080: {mode: PERMISSIVE}
EOF
out=""; for _ in $(seq 1 20); do out="$(kubectl -n legacy exec deploy/curl -- curl -sS --max-time 5 http://web.app:8080/headers 2>&1)"; [[ "$out" == *'"headers"'* ]] && break; sleep 2; done
x="$(xfcc <<<"$out")"; info "PERMISSIVE: plain HTTP answered; XFCC = $x"
ok=0; [[ "$out" == *'"headers"'* && "$x" == "(none)" ]] && ok=1
check "$ok" "risky fix: plain text accepted, and web has NO caller identity (any pod in the cluster looks the same)"
kubectl -n app delete peerauthentication web-permissive >/dev/null
out=""; for _ in $(seq 1 20); do out="$(kubectl -n legacy exec deploy/curl -- curl -sS --max-time 5 http://web.app:8080/get 2>&1)"; grep -Eq 'reset|Recv failure' <<<"$out" && break; sleep 2; done
ok=0; grep -Eq 'Connection reset by peer|Recv failure' <<<"$out" && ok=1; check "$ok" "PERMISSIVE removed: reset again"

# ---------------------------------------------------------------------------
step "Flow 5: mesh app -> external service (TLS origination)" \
  "app/client calls http://ext.pki.lab/ in plain HTTP. Its sidecar opens mutual TLS to HAProxy on the VM (:8443)."
why "the app has no TLS code and no key; the sidecar does it. The external side sees a normal client cert."
out="$(kubectl -n app exec deploy/client -c curl -- curl -sS --max-time 5 http://ext.pki.lab/ 2>&1)"; info "with DestinationRule:    $out"
ok=0; [[ "$out" == *"hello client CN=client.app.svc.cluster.local"* ]] && ok=1; check "$ok" "ext.pki.lab accepted the sidecar's client cert (Internal CA)"
show_cmd "kubectl -n app delete destinationrule ext-pki-lab"
kubectl -n app delete destinationrule ext-pki-lab >/dev/null
out=""; for _ in $(seq 1 15); do out="$(kubectl -n app exec deploy/client -c curl -- curl -sS --max-time 5 http://ext.pki.lab/ 2>&1)"; [[ "$out" != *hello* ]] && break; sleep 2; done
info "without DestinationRule: $(head -c 160 <<<"$out")"
ok=0; [[ "$out" != *hello* ]] && ok=1; check "$ok" "without it the sidecar sends PLAIN HTTP to a TLS port: the call fails (nothing protects it silently)"
kubectl apply -f "$K/flows/egress.yaml" >/dev/null
for _ in $(seq 1 20); do out="$(kubectl -n app exec deploy/client -c curl -- curl -sS --max-time 5 http://ext.pki.lab/ 2>&1)"; [[ "$out" == *hello* ]] && break; sleep 2; done
ok=0; [[ "$out" == *hello* ]] && ok=1; check "$ok" "DestinationRule back: ext.pki.lab answers again"

# ---------------------------------------------------------------------------
step "The price of credentialName at a sidecar" \
  "istiod gives a Secret to a sidecar only if the workload's ServiceAccount may LIST Secrets in its namespace."
why "the sidecar and the app share one ServiceAccount token. So the APP can now read every Secret in its namespace."
show_cmd "kubectl -n app exec deploy/client -c curl -- curl -H 'Authorization: Bearer <its own token>' https://kubernetes.default.svc/api/v1/namespaces/app/secrets"
names="$(kubectl -n app exec deploy/client -c curl -- sh -c 'curl -s --cacert /var/run/secrets/kubernetes.io/serviceaccount/ca.crt -H "Authorization: Bearer $(cat /var/run/secrets/kubernetes.io/serviceaccount/token)" https://kubernetes.default.svc/api/v1/namespaces/app/secrets' \
  | python3 -c 'import json,sys; print(" ".join(i["metadata"]["name"]+("[KEY]" if "tls.key" in i.get("data",{}) else "") for i in json.load(sys.stdin)["items"]))' 2>/dev/null)"
info "the app container can read: $names"
ok=0; [[ "$names" == *"pt-pki-lab[KEY]"* ]] && ok=1
check "$ok" "finding: app/client can read the private key of pt.pki.lab (another workload's server key)"
info "${YELLOW}Better: an egress gateway holds the client key in its own namespace (Istio's recommended pattern),${R}"
info "${YELLOW}or give the workload a namespace of its own. Do not mix workloads and other keys in one namespace.${R}"

summary
