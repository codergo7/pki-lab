#!/usr/bin/env bash
# Demo: mesh identity with OUR Mesh CA. Doc: doc/05-mesh-identity.md
#
#   make demo-mesh          press Enter between steps
#   make demo-mesh AUTO=1   run straight through
#
# Works in both phase 5 modes (plug-in CA or istio-csr). Read-only, except step 6:
# it creates Certificate legacy/forged-client and deletes it at the end (also on Ctrl-C).
set -uo pipefail
. "$(dirname "$0")/lib.sh"

export KUBECONFIG="$LAB_ROOT/.kube/config"
ROOT_CRT="$LAB_ROOT/pki/root/root.crt"
MESH_CRT="$LAB_ROOT/pki/mesh/mesh.crt"
[[ -f "$LAB_ROOT/build/edge.env" ]] && . "$LAB_ROOT/build/edge.env"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pki-demo-mesh.XXXXXX")"
cleanup() {
  kubectl -n legacy delete certificate forged-client --ignore-not-found >/dev/null 2>&1
  kubectl -n legacy delete secret forged-client --ignore-not-found >/dev/null 2>&1
  kubectl -n legacy exec deploy/openssl -- rm -rf /tmp/forged >/dev/null 2>&1
  rm -rf "$WORK"
}
trap cleanup EXIT INT TERM

kubectl -n app get deploy web >/dev/null 2>&1 || die "run 'make istio' first"
fpr() { openssl x509 -noout -fingerprint -sha256 "$@" | cut -d= -f2; }
# wl_cert NS APP: the workload cert chain Envoy is using right now -> $WORK/<app>.pem
wl_cert() {
  local pod; pod="$(kubectl -n "$1" get pod -l "app=$2" -o jsonpath='{.items[0].metadata.name}')"
  istioctl proxy-config secret "$pod" -n "$1" -o json | python3 -c '
import json, sys, base64
for s in json.load(sys.stdin)["dynamicActiveSecrets"]:
    t = s["secret"]
    if "tlsCertificate" in t:
        sys.stdout.buffer.write(base64.b64decode(t["tlsCertificate"]["certificateChain"]["inlineBytes"]))
    if "validationContext" in t:
        open(sys.argv[1], "wb").write(base64.b64decode(t["validationContext"]["trustedCa"]["inlineBytes"]))' \
    "$WORK/$2-rootca.pem" > "$WORK/$2.pem"
}
# The mesh anchor: Root R1 (phase 5) or only Mesh CA G1 (after the phase 7 fix, make demo-lifecycle)
ANCHOR=root; ANCHOR_CRT="$ROOT_CRT"; ANCHOR_CN="PKI Lab Root CA R1"
if [[ "$(kubectl -n app get cm istio-ca-root-cert -o jsonpath='{.data.root-cert\.pem}' 2>/dev/null | fpr)" == "$(fpr -in "$MESH_CRT")" ]]; then
  ANCHOR=mesh; ANCHOR_CRT="$MESH_CRT"; ANCHOR_CN="PKI Lab Mesh CA G1"
fi
lifetime_h() { echo $(( ( $(date -d "$(openssl x509 -in "$1" -noout -enddate | cut -d= -f2)" +%s) - $(date -d "$(openssl x509 -in "$1" -noout -startdate | cut -d= -f2)" +%s) ) / 3600 )); }
# s_client from the legacy namespace (no sidecar) to web.app:8080
legacy_tls() { kubectl -n legacy exec deploy/openssl -- sh -c "$1" 2>&1; }

# ---------------------------------------------------------------------------
step "Who signs the mesh certificates right now?" \
  "Phase 5A: istiod itself, with the Mesh CA key from Secret istio-system/cacerts (plug-in CA)." \
  "Phase 5B: cert-manager via istio-csr; istiod has no CA key and does not sign workloads."
why "the SPIFFE ID and the chain look the same in both modes. What changes is WHERE the CA key lives."
if helm -n istio-system status cert-manager-istio-csr >/dev/null 2>&1; then MODE=csr; else MODE=plugin; fi
ca_server="$(kubectl -n istio-system get deploy istiod -o jsonpath='{.spec.template.spec.containers[0].env[?(@.name=="ENABLE_CA_SERVER")].value}')"
has_cacerts=no; kubectl -n istio-system get secret cacerts >/dev/null 2>&1 && has_cacerts=yes
show_cmd "helm -n istio-system status cert-manager-istio-csr; kubectl -n istio-system get secret cacerts"
info "mode: ${B}$MODE${R}   istiod ENABLE_CA_SERVER=${ca_server:-true (default)}   Secret cacerts: $has_cacerts"
if [[ "$MODE" == plugin ]]; then
  ok=0; [[ "$has_cacerts" == yes && "$ca_server" != false ]] && ok=1
  check "$ok" "plug-in CA: istiod is the CA and holds the Mesh CA key (cacerts)"
else
  ok=0; [[ "$has_cacerts" == no && "$ca_server" == false ]] && ok=1
  check "$ok" "istio-csr: istiod CA server off, no cacerts; cert-manager holds the Mesh CA key"
  kubectl -n istio-system get certificaterequests -o custom-columns='REQUEST:.metadata.name,ISSUER:.spec.issuerRef.name,READY:.status.conditions[0].status' 2>/dev/null \
    | head -4 | sed 's/^/    /'
  info "${DIM}every sidecar CSR becomes a short-lived CertificateRequest (istio-csr deletes them after signing)${R}"
fi

# ---------------------------------------------------------------------------
step "A workload identity: the certificate Envoy uses for app/web" \
  "No DNS name, no useful subject: the identity is the URI SAN spiffe://<trust domain>/ns/<ns>/sa/<service account>."
why "the mesh does not care about the pod name or IP. It trusts the ServiceAccount, because that is what the CA checked."
show_cmd "istioctl proxy-config secret deploy/web -n app"
istioctl proxy-config secret deploy/web -n app 2>/dev/null | sed 's/^/    /'
wl_cert app web
show_cmd "openssl x509 -noout -subject -issuer -dates -ext subjectAltName,extendedKeyUsage"
openssl x509 -in "$WORK/web.pem" -noout -subject -issuer -dates -ext subjectAltName,extendedKeyUsage | sed 's/^/    /'
info "key: $(openssl x509 -in "$WORK/web.pem" -noout -text | grep -m1 -E 'Public-Key' | sed 's/^ *//')   certs in chain: $(grep -c 'BEGIN CERT' "$WORK/web.pem")"
ok=0; [[ "$(openssl x509 -in "$WORK/web.pem" -noout -ext subjectAltName | tail -1 | tr -d ' ')" == "URI:spiffe://pki.lab/ns/app/sa/web" ]] && ok=1
check "$ok" "SAN is exactly URI:spiffe://pki.lab/ns/app/sa/web"
ok=0; openssl x509 -in "$WORK/web.pem" -noout -ext extendedKeyUsage | grep -q 'TLS Web Client Authentication' \
  && openssl x509 -in "$WORK/web.pem" -noout -ext extendedKeyUsage | grep -q 'TLS Web Server Authentication' && ok=1
check "$ok" "EKU serverAuth AND clientAuth: every sidecar is both server and client"
h="$(lifetime_h "$WORK/web.pem")"
if [[ "$MODE" == plugin ]]; then want=24; else want=1; fi
ok=0; (( h == want )) && ok=1; check "$ok" "lifetime ${h} h (${MODE}: expected ${want} h; renewed by the sidecar agent, no restart)"

# ---------------------------------------------------------------------------
step "Does it chain to OUR root? Three places hold the anchor" \
  "1) Envoy's ROOTCA secret  2) ConfigMap istio-ca-root-cert (Istio copies it into every namespace)" \
  "3) ConfigMap pki-lab-roots (trust-manager, phase 4). All three must be the same R1."
why "one anchor for everything is simple, but it also means every CA under R1 is trusted by the mesh. See step 6."
show_cmd "openssl verify -CAfile root.crt -untrusted <chain> web.pem;  x509check -roots root.crt web.pem"
openssl x509 -in "$WORK/web.pem" -out "$WORK/web-leaf.pem"
awk 'f>0{print} /END CERT/{f++}' "$WORK/web.pem" > "$WORK/web-rest.pem"
expect_ok "openssl: web cert -> Mesh CA G1 -> Root R1" openssl verify -CAfile "$ROOT_CRT" -untrusted "$WORK/web-rest.pem" "$WORK/web-leaf.pem"
out="$(x509check -roots "$ROOT_CRT" -usage any "$WORK/web.pem" 2>&1)"; info "x509check: $out"
ok=0; [[ "$out" == OK* ]] && ok=1; check "$ok" "Go crypto/x509 agrees"
r="$(fpr -in "$ROOT_CRT")"; m="$(fpr -in "$ANCHOR_CRT")"
a="$(fpr -in "$WORK/web-rootca.pem")"
b="$(kubectl -n app get cm istio-ca-root-cert -o jsonpath='{.data.root-cert\.pem}' | fpr)"
c="$(kubectl -n app get cm pki-lab-roots -o jsonpath='{.data.root\.crt}' | fpr)"
info "R1 on disk           ${r:0:23}…"
[[ "$ANCHOR" == mesh ]] && info "Mesh CA G1 on disk   ${m:0:23}…"
info "Envoy ROOTCA         ${a:0:23}…"
info "istio-ca-root-cert   ${b:0:23}…"
info "pki-lab-roots        ${c:0:23}…"
if [[ "$ANCHOR" == root ]]; then
  ok=0; [[ -n "$r" && "$a" == "$r" && "$b" == "$r" && "$c" == "$r" ]] && ok=1; check "$ok" "all three anchors are Root R1"
else
  ok=0; [[ -n "$m" && "$a" == "$m" && "$b" == "$m" && "$c" == "$r" ]] && ok=1
  check "$ok" "narrow anchor (phase 7): the mesh trusts only Mesh CA G1; trust-manager still hands out R1 for everything else"
fi

# ---------------------------------------------------------------------------
step "STRICT, seen from outside the mesh (namespace legacy, no sidecar)" \
  "Plain HTTP is reset. A TLS client gets further: it sees the SPIFFE cert and a request for a client cert."
why "STRICT is mutual TLS: the server proves itself AND demands proof back. No client cert, no connection."
show_cmd "kubectl -n legacy exec deploy/curl -- curl http://web.app:8080/get"
out="$(kubectl -n legacy exec deploy/curl -- curl -sS --max-time 5 http://web.app:8080/get 2>&1)"
info "${DIM}$(grep -m1 "curl: " <<<"$out")${R}"
ok=0; grep -Eq 'Connection reset by peer|Recv failure' <<<"$out" && ok=1; check "$ok" "plain HTTP from outside the mesh is reset"
show_cmd "kubectl -n legacy exec deploy/openssl -- openssl s_client -connect web.app:8080"
out="$(legacy_tls 'printf "GET /get HTTP/1.1\r\nHost: web\r\nConnection: close\r\n\r\n" | timeout 8 openssl s_client -ign_eof -connect web.app:8080 -servername web.app.svc.cluster.local')"
grep -E '^ [0-9] s:|^   i:|Acceptable client certificate CA names|^O=PKI Lab, (OU=mesh, )?CN=PKI Lab (Root|Mesh)|Negotiated TLS1.3 group|alert' <<<"$out" | sed 's/^/    /'
ok=0; grep -A1 'Acceptable client certificate CA names' <<<"$out" | grep -q "CN=$ANCHOR_CN" && ok=1
check "$ok" "the sidecar asks for a client cert and names $ANCHOR_CN as acceptable CA"
ok=0; grep -q 'alert certificate required' <<<"$out" && ok=1
check "$ok" "without a client cert: TLS 1.3 alert 116 'certificate required'"

# ---------------------------------------------------------------------------
step "Who called me? The X-Forwarded-Client-Cert header" \
  "The server sidecar puts the VERIFIED peer identity into XFCC: By = me, URI = the caller."
why "the application gets the caller's identity for free, and AuthorizationPolicy matches on the same value."
show_cmd "kubectl -n app exec deploy/client -- curl -s http://web.app:8080/headers"
x="$(kubectl -n app exec deploy/client -c curl -- curl -s http://web.app:8080/headers | python3 -c 'import json,sys; print(json.load(sys.stdin)["headers"]["X-Forwarded-Client-Cert"][0])')"
info "XFCC: $x"
ok=0; grep -q 'URI=spiffe://pki.lab/ns/app/sa/client' <<<"$x" && ok=1; check "$ok" "mesh call: caller is spiffe://pki.lab/ns/app/sa/client"
gwmode="$(kubectl -n istio-system get gateway pki-gw -o jsonpath='{.spec.servers[0].tls.mode}' 2>/dev/null)"
if [[ "$gwmode" == MUTUAL && -n "${VM_IP:-}" ]]; then
  # phase 6: the gateway wants a client cert, so go through the LB; XFCC then holds one element per hop
  show_cmd "curl --cacert root.crt --resolve app.pki.lab:443:$VM_IP https://app.pki.lab/headers   (laptop -> LB -> gateway -> web)"
  x="$(curl -s --cacert "$ROOT_CRT" --resolve "app.pki.lab:443:$VM_IP" https://app.pki.lab/headers | python3 -c 'import json,sys,re; print(re.sub(r"Cert=\"[^\"]*\";","",json.load(sys.stdin)["headers"]["X-Forwarded-Client-Cert"][0]))' 2>/dev/null)"
  info "XFCC: ${x//,By=/$'\n'        By=}"
  ok=0; grep -q 'DNS=lb.pki.lab' <<<"$x" && grep -q 'URI=spiffe://pki.lab/ns/istio-system/sa/istio-ingressgateway' <<<"$x" && ok=1
  check "$ok" "two hops, two identities: the gateway saw the LB (DNS=lb.pki.lab), web saw the gateway (SPIFFE)"
elif [[ -n "${BRIDGE_IP:-}" ]]; then
  show_cmd "curl --cacert root.crt --resolve gw.pki.lab:443:$BRIDGE_IP https://gw.pki.lab/headers"
  x="$(curl -s --cacert "$ROOT_CRT" --resolve "gw.pki.lab:443:$BRIDGE_IP" https://gw.pki.lab/headers | python3 -c 'import json,sys; print(json.load(sys.stdin)["headers"]["X-Forwarded-Client-Cert"][0])' 2>/dev/null)"
  info "XFCC: $x"
  ok=0; grep -q 'URI=spiffe://pki.lab/ns/istio-system/sa/istio-ingressgateway' <<<"$x" && ok=1
  check "$ok" "via the gateway: caller is the gateway's identity, NOT the laptop (TLS ends at the gateway)"
fi

# ---------------------------------------------------------------------------
step "Finding: can the Internal CA mint a mesh identity? (anchor now: $ANCHOR)" \
  "Envoy trusts Root R1. The Internal CA is also under R1, and its name constraints only cover DNS: URIs are free." \
  "So a cert-manager Certificate from ClusterIssuer internal-ca, with a SPIFFE URI, IS a mesh identity."
why "the mesh anchor is wider than the mesh. This is the 'narrowest anchor' rule from phase 1, broken on purpose here."
show_cmd "Certificate legacy/forged-client: issuer internal-ca, uris [spiffe://pki.lab/ns/app/sa/client], usage client auth"
kubectl apply -f - >/dev/null <<'EOF'
apiVersion: cert-manager.io/v1
kind: Certificate
metadata: {name: forged-client, namespace: legacy}
spec:
  secretName: forged-client
  commonName: forged
  uris: [spiffe://pki.lab/ns/app/sa/client]
  usages: [digital signature, client auth]
  privateKey: {algorithm: ECDSA, size: 256}
  duration: 1h
  issuerRef: {name: internal-ca, kind: ClusterIssuer}
EOF
kubectl -n legacy wait --for=condition=Ready certificate/forged-client --timeout=60s >/dev/null
kubectl -n legacy get secret forged-client -o jsonpath='{.data.tls\.crt}' | base64 -d > "$WORK/f-all.pem"
kubectl -n legacy get secret forged-client -o jsonpath='{.data.tls\.key}' | base64 -d > "$WORK/f.key"
openssl x509 -in "$WORK/f-all.pem" -out "$WORK/f.crt"
awk 'f>0{print} /END CERT/{f++}' "$WORK/f-all.pem" > "$WORK/f-chain.pem"
openssl x509 -in "$WORK/f.crt" -noout -issuer -ext subjectAltName | sed 's/^/    /'
kubectl -n legacy exec deploy/openssl -- mkdir -p /tmp/forged >/dev/null
for f in f.crt f.key f-chain.pem; do kubectl -n legacy exec -i deploy/openssl -- sh -c "cat > /tmp/forged/$f" < "$WORK/$f"; done
info "${DIM}note: s_client -cert sends only the first cert; -cert_chain adds the Internal CA, or Envoy says 'unknown ca'${R}"
show_cmd "openssl s_client -connect web.app:8080 -cert f.crt -cert_chain internal.crt -key f.key   (from legacy, no sidecar)"
out="$(legacy_tls 'printf "GET /headers HTTP/1.1\r\nHost: web\r\nConnection: close\r\n\r\n" | timeout 8 openssl s_client -quiet -connect web.app:8080 -cert /tmp/forged/f.crt -cert_chain /tmp/forged/f-chain.pem -key /tmp/forged/f.key')"
grep -E 'HTTP/1.1|URI=|alert' <<<"$out" | sed 's/^ */    /' | cut -c1-200
if [[ "$ANCHOR" == root ]]; then
  ok=0; grep -q 'HTTP/1.1 200' <<<"$out" && grep -q 'URI=spiffe://pki.lab/ns/app/sa/client' <<<"$out" && ok=1
  check "$ok" "finding: a pod OUTSIDE the mesh passes STRICT as app/client, with a cert from the Internal CA"
  info "${YELLOW}Fixes (phase 7, make demo-lifecycle): give Istio the Mesh CA as its only anchor, or exclude${R}"
  info "${YELLOW}URI:pki.lab in the name constraints of the Edge, Kubernetes and Internal CAs (and limit who may use internal-ca).${R}"
else
  ok=0; grep -q 'alert unknown ca' <<<"$out" && ! grep -q 'HTTP/1.1 200' <<<"$out" && ok=1
  check "$ok" "fixed (phase 7): the same forged cert is now refused: 'unknown ca' (the mesh trusts only Mesh CA G1)"
fi

summary
