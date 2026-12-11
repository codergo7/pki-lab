#!/usr/bin/env bash
# Guided tour of Kubernetes' own PKI on the pki-lab cluster. Doc: doc/02-kubernetes-pki.md
#
#   make demo-k8s-pki          press Enter between steps
#   make demo-k8s-pki AUTO=1   run straight through
#
# Read-only for the cluster, except one CertificateSigningRequest (pki-lab-alice) that is
# deleted at the end (also on Ctrl-C). Test keys/certs live in a temp dir that is removed.
set -uo pipefail
. "$(dirname "$0")/lib.sh"

export KUBECONFIG="$LAB_ROOT/.kube/config"
CP=pki-lab-control-plane
PKI_DIR=/etc/kubernetes/pki
K8S_CRT="$LAB_ROOT/pki/kubernetes/kubernetes.crt"
K8S_KEY="$LAB_ROOT/pki/kubernetes/kubernetes.key"
ROOT_CRT="$LAB_ROOT/pki/root/root.crt"
CSR_NAME=pki-lab-alice

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pki-k8s.XXXXXX")"
cleanup() { kubectl delete csr "$CSR_NAME" --ignore-not-found >/dev/null 2>&1; rm -rf "$WORK"; }
trap cleanup EXIT INT TERM

kubectl get --raw /readyz >/dev/null 2>&1 || die "cluster not reachable: run 'make cluster'"
API="$(kubectl config view -o jsonpath='{.clusters[0].cluster.server}')"
REVIEW='{"apiVersion":"authentication.k8s.io/v1","kind":"SelfSubjectReview"}'

fp() { openssl x509 -in "$1" -noout -fingerprint -sha256 | cut -d= -f2; }
node_cp() { docker cp -q "$CP:$1" "$2"; }
# whoami NAME [curl args...]: ask the apiserver who the client cert NAME is; sets WHO and HTTP
whoami_cert() {
  local n="$1"; shift
  local out
  out="$(curl -sS -w $'\n%{http_code}' --cacert "$K8S_CRT" --cert "$WORK/$n.crt" --key "$WORK/$n.key" \
    -H 'Content-Type: application/json' "$@" -d "$REVIEW" "$API/apis/authentication.k8s.io/v1/selfsubjectreviews" 2>&1)"
  HTTP="${out##*$'\n'}"
  WHO="$(python3 -c '
import json, sys
d = json.loads(sys.argv[1])
u = d.get("status", {}).get("userInfo") if d.get("kind") == "SelfSubjectReview" else None
print("user=%s groups=%s" % (u["username"], u["groups"]) if u else d.get("message", "?"))
' "${out%$'\n'*}" 2>/dev/null || echo "?")"
  echo "  → HTTP $HTTP  $WHO"
}
# client_cert NAME SUBJECT CA_PREFIX: a 1-day client cert signed by our CA key on the laptop
client_cert() {
  openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$WORK/$1.key" 2>/dev/null
  openssl req -new -key "$WORK/$1.key" -subj "$2" -out "$WORK/$1.csr"
  printf 'basicConstraints=critical,CA:false\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=clientAuth\n' > "$WORK/client.ext"
  openssl x509 -req -in "$WORK/$1.csr" -CA "$3.crt" -CAkey "$3.key" -days 1 -extfile "$WORK/client.ext" -out "$WORK/$1.crt" 2>/dev/null
}

echo "${B}Kubernetes' own PKI, on the pki-lab cluster${R}  ${DIM}($API)${R}"

# ---------------------------------------------------------------------------
step "Four trust domains in one control plane" \
  "kubeadm lists every certificate and the CA that signed it."
why "Kubernetes is not one PKI but four: cluster CA, etcd CA, front-proxy CA, and the service-account key (not a CA)."
show_cmd "docker exec $CP kubeadm certs check-expiration"
docker exec "$CP" kubeadm certs check-expiration 2>/dev/null | grep -v '^\[' | sed '/^$/d;s/^/  /'
for f in ca.crt etcd/ca.crt front-proxy-ca.crt; do node_cp "$PKI_DIR/$f" "$WORK/$(echo "$f" | tr / -)"; done
ok=0; [[ "$(fp "$WORK/ca.crt")" == "$(fp "$K8S_CRT")" ]] && ok=1
check "$ok" "ca = OUR Kubernetes CA G1 (chains to PKI Lab Root CA R1)"
for c in etcd-ca.crt front-proxy-ca.crt; do
  ok=0; [[ "$(openssl x509 -in "$WORK/$c" -noout -subject)" == "subject=$(openssl x509 -in "$WORK/$c" -noout -issuer | cut -d= -f2-)" ]] && ok=1
  check "$ok" "${c%.crt} is self-signed by kubeadm ($(openssl x509 -in "$WORK/$c" -noout -subject | cut -d= -f2-)), a separate trust domain"
done

# ---------------------------------------------------------------------------
step "The missing intermediate, live" \
  "The apiserver sends only its leaf. Which CA file do you need to verify it?"
why "a server that does not send its intermediate forces every client to have it. This is the #1 chain bug in real life."
show_cmd "openssl s_client -connect ${API#https://} -showcerts"
openssl s_client -connect "${API#https://}" -showcerts </dev/null 2>/dev/null | grep -E '^ *[0-9] s:|^ *i:' | sed 's/^/  /'
expect_fail "curl --cacert root.crt: fails, the intermediate is missing" 'unable to get local issuer certificate' \
  curl -sS --cacert "$ROOT_CRT" "$API/readyz"
expect_ok   "curl --cacert kubernetes-chain.pem (intermediate + root): works" \
  curl -fsS --cacert "$LAB_ROOT/pki/kubernetes/kubernetes-chain.pem" "$API/readyz"
expect_ok   "curl --cacert kubernetes.crt (intermediate only): works, it is the anchor" \
  curl -fsS --cacert "$K8S_CRT" "$API/readyz"
info "${DIM}kubectl does the same: the kubeconfig's certificate-authority-data is the intermediate, not the root.${R}"
info "${DIM}Go and curl accept any CA in the trust store as an anchor ('partial chain'). Plain 'openssl verify' does not.${R}"

# ---------------------------------------------------------------------------
step "Who trusts which CA? (kube-apiserver flags)" \
  "Every --*-ca-file flag is a separate trust decision."
why "to understand a PKI, list the verifiers, not the issuers: each flag below answers 'whose certificates do I accept?'."
docker exec "$CP" grep -E -- '--(client-ca-file|requestheader-client-ca-file|requestheader-allowed-names|etcd-cafile|kubelet-certificate-authority|service-account-key-file)' \
  /etc/kubernetes/manifests/kube-apiserver.yaml | sed 's/^ *- /    /'
ok=0; docker exec "$CP" grep -q -- '--kubelet-certificate-authority' /etc/kubernetes/manifests/kube-apiserver.yaml || ok=1
check "$ok" "finding: --kubelet-certificate-authority is NOT set: the apiserver does not verify kubelets (see step 7)"

# ---------------------------------------------------------------------------
step "etcd only trusts the etcd CA" \
  "Inside the node: call etcd with the apiserver's etcd client cert, then with a cert from the cluster CA."
why "etcd holds every Secret. A cluster-CA cert (every kubelet has one) must not be able to read it."
show_cmd "curl --cert apiserver-etcd-client.crt https://127.0.0.1:2379/health"
expect_ok   "etcd-ca cert: etcd answers {\"health\":\"true\"}" \
  docker exec "$CP" curl -fsS --cacert $PKI_DIR/etcd/ca.crt --cert $PKI_DIR/apiserver-etcd-client.crt --key $PKI_DIR/apiserver-etcd-client.key https://127.0.0.1:2379/health
expect_fail "cluster-CA cert (apiserver-kubelet-client): etcd refuses the handshake" 'unknown ca' \
  docker exec "$CP" curl -sS --cacert $PKI_DIR/etcd/ca.crt --cert $PKI_DIR/apiserver-kubelet-client.crt --key $PKI_DIR/apiserver-kubelet-client.key https://127.0.0.1:2379/health

# ---------------------------------------------------------------------------
step "Why the front-proxy CA must be separate" \
  "The aggregation layer authenticates with a front-proxy cert, then passes the real user in X-Remote-User."
why "the apiserver BELIEVES those headers from a front-proxy cert. If the cluster CA could sign front-proxy certs, every kubelet could claim to be anyone."
for f in front-proxy-client.crt front-proxy-client.key; do node_cp "$PKI_DIR/$f" "$WORK/$f"; done
kubectl config view --raw -o jsonpath='{.users[0].user.client-certificate-data}' | base64 -d > "$WORK/admin.crt"
kubectl config view --raw -o jsonpath='{.users[0].user.client-key-data}' | base64 -d > "$WORK/admin.key"
info "admin cert ($(openssl x509 -in "$WORK/admin.crt" -noout -subject | cut -d= -f2-)) + header X-Remote-User: mallory"
whoami_cert admin -H 'X-Remote-User: mallory'
ok=0; [[ "$WHO" == user=kubernetes-admin* ]] && ok=1
check "$ok" "cluster-CA cert: the header is ignored, you are who the cert says"
info "front-proxy-client cert + X-Remote-User: mallory, X-Remote-Group: system:masters"
whoami_cert front-proxy-client -H 'X-Remote-User: mallory' -H 'X-Remote-Group: system:masters'
ok=0; [[ "$WHO" == *mallory*system:masters* ]] && ok=1
check "$ok" "front-proxy cert: the apiserver believes the headers: mallory is now cluster-admin"

# ---------------------------------------------------------------------------
step "The cluster CA key IS cluster-admin" \
  "Sign 'CN=mallory, O=system:masters' on the laptop with pki/kubernetes/kubernetes.key. Then the same with the MESH CA."
why "Kubernetes authenticates client certs by CN (user) and O (groups). Whoever holds ca.key can mint any user, and there is no revocation."
client_cert forged      "/O=system:masters/CN=mallory" "${K8S_KEY%.key}"
client_cert mesh-forged "/O=system:masters/CN=mallory" "$LAB_ROOT/pki/mesh/mesh"
whoami_cert forged
ok=0; [[ "$HTTP" == 201 && "$WHO" == *system:masters* ]] && ok=1
check "$ok" "cert signed by the Kubernetes CA key: authenticated as mallory in system:masters"
code="$(curl -sS -o /dev/null -w '%{http_code}' --cacert "$K8S_CRT" --cert "$WORK/forged.crt" --key "$WORK/forged.key" "$API/api/v1/namespaces/kube-system/secrets")"
ok=0; [[ "$code" == 200 ]] && ok=1
check "$ok" "...and can list Secrets in kube-system (HTTP $code)"
whoami_cert mesh-forged
ok=0; [[ "$HTTP" == 401 ]] && ok=1
check "$ok" "same subject signed by the MESH CA (same root!): 401 Unauthorized, narrow anchor works"

# ---------------------------------------------------------------------------
step "Kubelet certificates: client from our CA, serving self-signed" \
  "Each kubelet has two certs in /var/lib/kubelet/pki."
why "the client cert proves the node to the apiserver; the serving cert should prove the kubelet to the apiserver (logs, exec), but nobody checks it here."
for n in pki-lab-control-plane pki-lab-worker; do
  # kubelet-client-current.pem is a symlink (rotation swaps it); docker cp would copy the link itself
  docker exec "$n" cat /var/lib/kubelet/pki/kubelet-client-current.pem > "$WORK/$n-client.pem"
  docker cp -q "$n:/var/lib/kubelet/pki/kubelet.crt" "$WORK/$n-serving.crt"
  info "${B}$n${R}"
  info "  client:  $(openssl x509 -in "$WORK/$n-client.pem" -noout -subject | cut -d= -f2-)   issuer: $(openssl x509 -in "$WORK/$n-client.pem" -noout -issuer | sed 's/.*CN=//')"
  info "  serving: $(openssl x509 -in "$WORK/$n-serving.crt" -noout -subject | cut -d= -f2-)   issuer: $(openssl x509 -in "$WORK/$n-serving.crt" -noout -issuer | sed 's/.*CN=//')"
  expect_ok "$n kubelet client cert chains to OUR root" \
    x509check -roots "$ROOT_CRT" -inter "$K8S_CRT" -usage client "$WORK/$n-client.pem"
  expect_fail "$n kubelet serving cert does NOT chain to our root (self-signed by the kubelet)" 'unknown authority' \
    x509check -roots "$ROOT_CRT" -inter "$K8S_CRT" -usage server "$WORK/$n-serving.crt"
done
info "${DIM}Fix in production: kubelet serverTLSBootstrap: true (serving certs via the CSR API) + --kubelet-certificate-authority.${R}"

# ---------------------------------------------------------------------------
step "The CSR API: let the cluster sign a user cert" \
  "alice sends a CSR; an admin approves it; kube-controller-manager signs it with OUR Kubernetes CA."
why "this is how kubelets get their client certs (TLS bootstrap) and how you can issue short-lived user certs without touching ca.key."
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$WORK/alice.key" 2>/dev/null
openssl req -new -key "$WORK/alice.key" -subj "/O=pki-lab-devs/CN=alice" -out "$WORK/alice.csr"
kubectl delete csr "$CSR_NAME" --ignore-not-found >/dev/null
show_cmd "kubectl apply -f csr.yaml   (signerName: kubernetes.io/kube-apiserver-client, expirationSeconds: 3600)"
kubectl apply -f - >/dev/null <<EOF
apiVersion: certificates.k8s.io/v1
kind: CertificateSigningRequest
metadata: {name: $CSR_NAME}
spec:
  request: $(base64 -w0 "$WORK/alice.csr")
  signerName: kubernetes.io/kube-apiserver-client
  expirationSeconds: 3600
  usages: [client auth]
EOF
show_cmd "kubectl certificate approve $CSR_NAME"
kubectl certificate approve "$CSR_NAME" >/dev/null
for _ in $(seq 1 20); do
  kubectl get csr "$CSR_NAME" -o jsonpath='{.status.certificate}' 2>/dev/null | base64 -d > "$WORK/alice.crt" 2>/dev/null
  [[ -s "$WORK/alice.crt" ]] && break; sleep 0.5
done
kubectl get csr "$CSR_NAME" | sed 's/^/  /'
info "$(openssl x509 -in "$WORK/alice.crt" -noout -subject -startdate -enddate | paste -sd' ')"
expect_ok "alice's cert chains to OUR root" x509check -roots "$ROOT_CRT" -inter "$K8S_CRT" -usage client "$WORK/alice.crt"
nb="$(date -d "$(openssl x509 -in "$WORK/alice.crt" -noout -startdate | cut -d= -f2)" +%s)"
ok=0; (( $(date +%s) - nb >= 240 )) && ok=1
check "$ok" "notBefore is backdated ~5 minutes ($(( ($(date +%s) - nb) / 60 )) min ago): tolerance for clock skew between nodes"
whoami_cert alice
ok=0; [[ "$WHO" == *user=alice*pki-lab-devs* ]] && ok=1
check "$ok" "the apiserver sees user alice, group pki-lab-devs (from CN and O)"
kubectl delete csr "$CSR_NAME" >/dev/null
whoami_cert alice
ok=0; [[ "$WHO" == *user=alice* ]] && ok=1
check "$ok" "CSR deleted, cert STILL works: Kubernetes has no certificate revocation (no CRL, no OCSP)"
info "${DIM}The only defences: short lifetimes (expirationSeconds), RBAC on the identity, or rotating the whole CA.${R}"

# ---------------------------------------------------------------------------
step "Service-account tokens: signed, but not by a CA" \
  "Pods authenticate with JWTs signed by sa.key. There is no certificate and no chain."
why "the fourth trust domain. Verifiers fetch the public key from the OIDC discovery endpoint (JWKS), not from a CA."
tok="$(kubectl create token default --duration 10m)"
python3 - "$tok" <<'PY'
import base64, json, sys
h, p = (json.loads(base64.urlsafe_b64decode(x + "=" * (-len(x) % 4))) for x in sys.argv[1].split(".")[:2])
print(f"  header: alg={h['alg']} kid={h['kid'][:16]}...")
print(f"  claims: iss={p['iss']} sub={p['sub']} aud={p['aud']} exp-iat={p['exp']-p['iat']}s")
PY
iss="$(kubectl get --raw /.well-known/openid-configuration | python3 -c 'import json,sys;print(json.load(sys.stdin)["issuer"])')"
ok=0; [[ "$iss" == https://kubernetes.default.svc.cluster.local ]] && ok=1
check "$ok" "OIDC discovery issuer = $iss (the key comes from /openid/v1/jwks)"
ok=0; docker exec "$CP" sh -c "head -1 $PKI_DIR/sa.key" | grep -q 'PRIVATE KEY' && ! docker exec "$CP" test -f "$PKI_DIR/sa.crt" && ok=1
check "$ok" "sa.key / sa.pub is a bare key pair: no sa.crt exists"

summary
