#!/usr/bin/env bash
# Demo: cert-manager and trust-manager with the Internal CA. Doc: doc/04-cert-manager-and-trust.md
#
#   make demo-certmanager          press Enter between steps
#   make demo-certmanager AUTO=1   run straight through
#
# Creates namespace pki-demo (certificates, pods) and deletes it at the end (also on Ctrl-C).
set -uo pipefail
. "$(dirname "$0")/lib.sh"

export KUBECONFIG="$LAB_ROOT/.kube/config"
NS=pki-demo
CURL_IMAGE="${CURL_IMAGE:-curlimages/curl:8.24.0}"
ROOT_CRT="$LAB_ROOT/pki/root/root.crt"
INT_CRT="$LAB_ROOT/pki/internal/internal.crt"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pki-demo-cm.XXXXXX")"
cleanup() { kubectl delete namespace "$NS" --ignore-not-found --wait=false >/dev/null 2>&1; rm -rf "$WORK"; }
trap cleanup EXIT INT TERM

kubectl -n istio-system get certificate gw-pki-lab >/dev/null 2>&1 || die "run 'make certmanager' first"
secret_file() { kubectl -n "$1" get secret "$2" -o jsonpath="{.data.${3//./\\.}}" | base64 -d; }
# cert NAME SPEC-YAML: create a Certificate in $NS from the internal-ca ClusterIssuer
cert() {
  kubectl apply -f - >/dev/null <<EOF
apiVersion: cert-manager.io/v1
kind: Certificate
metadata: {name: $1, namespace: $NS}
spec:
  secretName: $1
  issuerRef: {name: internal-ca, kind: ClusterIssuer}
$(sed 's/^/  /' <<<"$2")
EOF
  kubectl -n "$NS" wait --for=condition=Ready "certificate/$1" --timeout=60s >/dev/null
}
# curl_pod NAME [with-bundle]: run curl https://app.pki.lab in a pod; prints its log, returns its exit status
curl_pod() {
  local mount=""
  [[ "${2:-}" == with-bundle ]] && mount='
    volumeMounts: [{name: trust, mountPath: /trust}]
  volumes: [{name: trust, configMap: {name: pki-lab-roots}}]'
  local cacert=""; [[ -n "$mount" ]] && cacert="--cacert /trust/root.crt"
  kubectl -n "$NS" delete pod "$1" --ignore-not-found >/dev/null 2>&1
  kubectl apply -f - >/dev/null <<EOF
apiVersion: v1
kind: Pod
metadata: {name: $1, namespace: $NS}
spec:
  restartPolicy: Never
  containers:
  - name: curl
    image: $CURL_IMAGE
    command: ["sh", "-c", "curl -sS --max-time 10 $cacert https://app.pki.lab/lb"]$mount
EOF
  kubectl -n "$NS" wait --for=jsonpath='{.status.phase}'=Succeeded "pod/$1" --timeout=90s >/dev/null 2>&1
  kubectl -n "$NS" logs "$1" 2>&1
  [[ "$(kubectl -n "$NS" get pod "$1" -o jsonpath='{.status.phase}')" == Succeeded ]]
}

echo "${B}cert-manager and trust-manager with the Internal CA${R}"
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f - >/dev/null

# ---------------------------------------------------------------------------
step "From a Certificate to a Secret" \
  "Certificate -> CertificateRequest (the CSR) -> signed by ClusterIssuer internal-ca -> Secret with tls.crt, tls.key, ca.crt."
why "you declare WHAT you need; cert-manager owns the HOW: key, CSR, signing, storage and renewal."
show_cmd "kubectl -n istio-system get certificate,certificaterequest"
kubectl -n istio-system get certificate,certificaterequest 2>/dev/null | sed 's/^/  /'
show_cmd "kubectl -n istio-system get secret gw-pki-lab-tls -o jsonpath='{.data}' | jq keys"
info "keys: $(kubectl -n istio-system get secret gw-pki-lab-tls -o jsonpath='{.data}' | python3 -c 'import json,sys;print(", ".join(sorted(json.load(sys.stdin))))')"
ok=0; [[ "$(kubectl -n istio-system get secret gw-pki-lab-tls -o jsonpath='{.metadata.annotations.cert-manager\.io/issuer-name}')" == internal-ca ]] && ok=1
check "$ok" "the Secret records its issuer (annotation cert-manager.io/issuer-name=internal-ca)"

# ---------------------------------------------------------------------------
step "The defaults trap: a Certificate with only dnsNames" \
  "No privateKey, no usages, no duration: see what cert-manager picks."
why "defaults are policy too. Here they mean RSA 2048, 90 days and NO extended key usage (valid for any purpose)."
cert defaults "dnsNames: [defaults.pki.lab]"
secret_file "$NS" defaults tls.crt > "$WORK/defaults.crt"
openssl x509 -in "$WORK/defaults.crt" -noout -dates -ext keyUsage,extendedKeyUsage 2>&1 | sed 's/^/    /'
info "    $(openssl x509 -in "$WORK/defaults.crt" -noout -text | grep 'Public-Key:' | xargs)"
ok=0; openssl x509 -in "$WORK/defaults.crt" -noout -text | grep -q 'Public-Key: (2048 bit)' && ok=1
check "$ok" "default key: RSA 2048"
d=$(( $(date -d "$(openssl x509 -in "$WORK/defaults.crt" -noout -enddate | cut -d= -f2)" +%s) - $(date -d "$(openssl x509 -in "$WORK/defaults.crt" -noout -startdate | cut -d= -f2)" +%s) ))
ok=0; (( d == 90 * 86400 )) && ok=1; check "$ok" "default lifetime: $(( d / 86400 )) days"
ok=0; openssl x509 -in "$WORK/defaults.crt" -noout -ext extendedKeyUsage 2>&1 | grep -q 'Extended Key Usage' || ok=1
check "$ok" "no extendedKeyUsage at all: the cert is usable as server AND client"
info "${DIM}The gateway cert sets privateKey (ECDSA 256), usages (server auth), duration 24h: k8s/gateway/gateway-cert.yaml${R}"

# ---------------------------------------------------------------------------
step "Ready=True, but nobody will accept it" \
  "Ask the Internal CA for www.google.com. Its name constraints only allow pki.lab and cluster.local."
why "a CA signs whatever it is asked. Name constraints are checked by VERIFIERS, so cert-manager happily reports success."
cert evil "dnsNames: [www.google.com]"
show_cmd "kubectl -n $NS get certificate evil"
kubectl -n "$NS" get certificate evil | sed 's/^/  /'
secret_file "$NS" evil tls.crt > "$WORK/evil.crt"
ok=0; [[ "$(kubectl -n "$NS" get certificate evil -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')" == True ]] && ok=1
check "$ok" "cert-manager: Ready=True for www.google.com"
expect_fail "Go x509 refuses it" 'not authorized to sign for this name' \
  x509check -roots "$ROOT_CRT" -usage any "$WORK/evil.crt"
expect_fail "OpenSSL refuses it" 'permitted subtree violation' \
  openssl verify -CAfile "$ROOT_CRT" -untrusted <(sed -n '/BEGIN/,$p' "$WORK/evil.crt" | awk '/BEGIN CERT/{n++} n==2') "$WORK/evil.crt"
info "${DIM}Name constraints protect the world. To stop the request itself, use cert-manager approver-policy:${R}"
info "${DIM}a CertificateRequestPolicy that only allows *.pki.lab / *.cluster.local for this issuer.${R}"

# ---------------------------------------------------------------------------
step "Renewal with key rotation, live" \
  "duration 1h, renewBefore 59m: cert-manager renews about every minute. rotationPolicy Always = a NEW key each time."
why "renewal must be automatic and boring; a new key each time limits how long a stolen key is useful."
cert renew "dnsNames: [renew.pki.lab]
usages: [digital signature, server auth]
privateKey: {algorithm: ECDSA, size: 256, rotationPolicy: Always}
duration: 1h
renewBefore: 59m"
rev0="$(kubectl -n "$NS" get certificate renew -o jsonpath='{.status.revision}')"
serial0="$(secret_file "$NS" renew tls.crt | openssl x509 -noout -serial | cut -d= -f2)"
key0="$(secret_file "$NS" renew tls.key | openssl pkey -pubout 2>/dev/null | sha256sum | cut -c1-16)"
info "revision $rev0  serial ${serial0:0:16}…  pubkey ${key0}  next renewal: $(kubectl -n "$NS" get certificate renew -o jsonpath='{.status.renewalTime}')"
for _ in $(seq 1 36); do
  rev="$(kubectl -n "$NS" get certificate renew -o jsonpath='{.status.revision}')"
  [[ "$rev" != "$rev0" ]] && kubectl -n "$NS" get certificate renew -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' | grep -q True && break
  printf '\r  %s waiting for revision %s ...' "$(date +%T)" "$((rev0 + 1))"; sleep 5
done; echo
serial1="$(secret_file "$NS" renew tls.crt | openssl x509 -noout -serial | cut -d= -f2)"
key1="$(secret_file "$NS" renew tls.key | openssl pkey -pubout 2>/dev/null | sha256sum | cut -c1-16)"
info "revision $rev  serial ${serial1:0:16}…  pubkey ${key1}"
ok=0; (( rev > rev0 )) && ok=1; check "$ok" "renewed by cert-manager: revision $rev0 -> $rev"
ok=0; [[ "$serial1" != "$serial0" ]] && ok=1; check "$ok" "new serial"
ok=0; [[ "$key1" != "$key0" ]] && ok=1; check "$ok" "new private key (rotationPolicy: Always)"
info "${DIM}Same Secret name, new content: pods that mount it see the new files after the kubelet sync (~1 min).${R}"

# ---------------------------------------------------------------------------
step "trust-manager: trust is opt-in per namespace" \
  "A pod in $NS calls the edge (https://app.pki.lab, phase 3). First without our root, then with the bundle."
why "the edge cert chains to OUR root; a workload can only verify it if the root is in its trust store."
expect_fail "no bundle: the image's public CA store does not know our root" 'unable to get local issuer certificate|SSL certificate problem' \
  curl_pod no-bundle
show_cmd "kubectl label namespace $NS pki-lab.io/trust=enabled"
kubectl label namespace "$NS" pki-lab.io/trust=enabled --overwrite >/dev/null
for _ in $(seq 1 30); do kubectl -n "$NS" get configmap pki-lab-roots >/dev/null 2>&1 && break; sleep 1; done
ok=0; kubectl -n "$NS" get configmap pki-lab-roots >/dev/null 2>&1 && ok=1
check "$ok" "trust-manager created ConfigMap pki-lab-roots in $NS within seconds of the label"
out="$(curl_pod with-bundle with-bundle)"; rc=$?
info "→ $out"
ok=0; (( rc == 0 )) && [[ "$out" == pki-lb:* ]] && ok=1
check "$ok" "with the bundle mounted: curl --cacert /trust/root.crt https://app.pki.lab works from the pod"
kubectl label namespace "$NS" pki-lab.io/trust- >/dev/null
for _ in $(seq 1 30); do kubectl -n "$NS" get configmap pki-lab-roots >/dev/null 2>&1 || break; sleep 1; done
ok=0; kubectl -n "$NS" get configmap pki-lab-roots >/dev/null 2>&1 || ok=1
check "$ok" "label removed: trust-manager removed the ConfigMap again"

# ---------------------------------------------------------------------------
step "Preview of phase 6: which CA should the GATEWAY trust for client certs?" \
  "The gateway Secret's ca.crt is the ROOT. For tls.mode MUTUAL, Istio would use it to verify client certs."
why "everything chains to the root, so 'ca.crt = root' accepts client certs from EVERY intermediate: mesh, edge, Kubernetes."
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$WORK/c.key" 2>/dev/null
openssl req -new -key "$WORK/c.key" -subj "/O=pki-lab test" -out "$WORK/c.csr"
printf 'basicConstraints=critical,CA:false\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=clientAuth\nsubjectAltName=URI:spiffe://pki.lab/ns/app/sa/web\n' > "$WORK/c.ext"
openssl x509 -req -in "$WORK/c.csr" -CA "$LAB_ROOT/pki/mesh/mesh.crt" -CAkey "$LAB_ROOT/pki/mesh/mesh.key" -days 1 -extfile "$WORK/c.ext" -out "$WORK/c.crt" 2>/dev/null
info "a client cert from the MESH CA: $(openssl x509 -in "$WORK/c.crt" -noout -ext subjectAltName | tail -1 | xargs)"
expect_ok   "anchor = root.crt (the Secret's ca.crt): ACCEPTED as a client" \
  x509check -roots "$ROOT_CRT" -inter "$LAB_ROOT/pki/mesh/mesh.crt" -usage client "$WORK/c.crt"
expect_fail "anchor = Internal CA only: refused" 'unknown authority' \
  x509check -roots "$INT_CRT" -inter "$LAB_ROOT/pki/mesh/mesh.crt" -usage client "$WORK/c.crt"
info "${DIM}Phase 6 gives the gateway a separate CA Secret (gw-pki-lab-tls-cacert) holding only the Internal CA.${R}"

summary
