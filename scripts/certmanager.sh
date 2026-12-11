#!/usr/bin/env bash
# Phase 4: cert-manager + trust-manager + the Internal CA issuer + the gateway certificate.
# Doc: doc/04-cert-manager-and-trust.md
#
#   make certmanager          (AUTO=1: no pauses)
#
# Idempotent (helm upgrade --install, kubectl apply). Only touches the pki-lab cluster.
set -uo pipefail
. "$(dirname "$0")/lib.sh"

export KUBECONFIG="$LAB_ROOT/.kube/config"
CERT_MANAGER_VERSION="${CERT_MANAGER_VERSION:?set by the Makefile}"
TRUST_MANAGER_VERSION="${TRUST_MANAGER_VERSION:?set by the Makefile}"
CHARTS=oci://quay.io/jetstack/charts
ROOT_CRT="$LAB_ROOT/pki/root/root.crt"
INT_CRT="$LAB_ROOT/pki/internal/internal.crt"
INT_KEY="$LAB_ROOT/pki/internal/internal.key"
K="$LAB_ROOT/k8s"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pki-cm.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT INT TERM

secret_file() { kubectl -n "$1" get secret "$2" -o jsonpath="{.data.${3//./\\.}}" | base64 -d; }
# apply_retry FILE: webhooks can refuse connections for a few seconds after "helm --wait"
apply_retry() {
  local i
  for i in $(seq 1 30); do kubectl apply -f "$1" >/dev/null 2>"$WORK/apply.err" && return 0; sleep 2; done
  cat "$WORK/apply.err"; return 1
}
can_i() { kubectl auth can-i get secret/internal-ca -n cert-manager --as="$1" 2>/dev/null; }

echo "${B}PKI lab: cert-manager, trust-manager, Internal CA issuer, gateway certificate${R}"

# ---------------------------------------------------------------------------
step "Preflight"
why "the Internal CA comes from the ceremony; the cluster from phase 2."
kubectl get --raw /readyz >/dev/null 2>&1 || die "cluster not reachable: run 'make cluster'"
for f in "$ROOT_CRT" "$INT_CRT" "$INT_KEY"; do [[ -f "$f" ]] || die "missing $f: run 'make ceremony'"; done
expect_ok "Internal CA chains to our root" openssl verify -CAfile "$ROOT_CRT" "$INT_CRT"

# ---------------------------------------------------------------------------
step "Install cert-manager $CERT_MANAGER_VERSION" "Helm chart $CHARTS/cert-manager, CRDs included."
why "cert-manager turns 'I need a certificate' (a Certificate resource) into a key, a CSR, a signed cert and its renewal."
show_cmd "helm upgrade --install cert-manager $CHARTS/cert-manager --version $CERT_MANAGER_VERSION -n cert-manager"
helm upgrade --install cert-manager "$CHARTS/cert-manager" --version "$CERT_MANAGER_VERSION" \
  -n cert-manager --create-namespace -f "$K/cert-manager/values.yaml" --wait --timeout 5m >/dev/null 2>"$WORK/err" \
  || { cat "$WORK/err"; die "cert-manager install failed"; }
v="$(kubectl -n cert-manager get deploy cert-manager -o jsonpath='{.spec.template.spec.containers[0].image}')"
ok=0; [[ "$v" == *":$CERT_MANAGER_VERSION"* ]] && ok=1; check "$ok" "cert-manager running: ${v##*/}"
cat > "$WORK/probe.yaml" <<'YAML'
apiVersion: cert-manager.io/v1
kind: Certificate
metadata: {name: webhook-probe, namespace: default}
spec: {secretName: webhook-probe, dnsNames: [probe.pki.lab], issuerRef: {name: internal-ca, kind: ClusterIssuer}}
YAML
for _ in $(seq 1 30); do kubectl apply --dry-run=server -f "$WORK/probe.yaml" >/dev/null 2>&1 && break; sleep 2; done
expect_ok "cert-manager webhook validates a Certificate (server-side dry-run)" kubectl apply --dry-run=server -f "$WORK/probe.yaml"

# ---------------------------------------------------------------------------
step "The Internal CA as a ClusterIssuer" \
  "Secret cert-manager/internal-ca: tls.crt = Internal CA G1, tls.key = its key, ca.crt = our root."
why "this Secret IS the CA. Kubernetes RBAC on it is now the only thing between an attacker and a valid cert."
kubectl -n cert-manager create secret generic internal-ca \
  --from-file=tls.crt="$INT_CRT" --from-file=tls.key="$INT_KEY" --from-file=ca.crt="$ROOT_CRT" \
  --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl apply -f "$K/cert-manager/internal-issuer.yaml" >/dev/null
expect_ok "ClusterIssuer internal-ca is Ready" kubectl wait --for=condition=Ready clusterissuer/internal-ca --timeout=60s
ok=0; cmp -s <(secret_file cert-manager internal-ca tls.crt) "$INT_CRT" && ok=1
check "$ok" "the issuer signs with OUR Internal CA G1"

# ---------------------------------------------------------------------------
step "Install trust-manager $TRUST_MANAGER_VERSION, trust namespace 'pki-trust'" \
  "Bundle pki-lab-roots copies root.crt into every namespace labelled pki-lab.io/trust=enabled."
why "every client needs the root, in every namespace, and must get the new one when we rotate. Copying by hand does not scale."
kubectl create namespace pki-trust --dry-run=client -o yaml | kubectl apply -f - >/dev/null
helm upgrade --install trust-manager "$CHARTS/trust-manager" --version "$TRUST_MANAGER_VERSION" \
  -n cert-manager -f "$K/trust/values.yaml" --wait --timeout 5m >/dev/null 2>"$WORK/err" \
  || { cat "$WORK/err"; die "trust-manager install failed"; }
kubectl -n pki-trust create configmap pki-lab-root --from-file=root.crt="$ROOT_CRT" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
apply_retry "$K/trust/bundle.yaml" || die "Bundle apply failed"
apply_retry "$K/gateway/gateway-cert.yaml" || die "gateway cert apply failed"   # creates istio-system (labelled) as well
for _ in $(seq 1 30); do kubectl -n istio-system get configmap pki-lab-roots >/dev/null 2>&1 && break; sleep 1; done
expect_ok "Bundle pki-lab-roots is Synced" kubectl wait --for=condition=Synced bundle/pki-lab-roots --timeout=60s
# compare fingerprints, not bytes: trust-manager normalises PEM (it drops the final newline)
fpr() { openssl x509 -noout -fingerprint -sha256 "$@" | cut -d= -f2; }
ok=0; [[ "$(kubectl -n istio-system get configmap pki-lab-roots -o jsonpath='{.data.root\.crt}' | fpr)" == "$(fpr -in "$ROOT_CRT")" ]] && ok=1
check "$ok" "istio-system (labelled) got ConfigMap pki-lab-roots = our root"
ok=0; kubectl -n default get configmap pki-lab-roots >/dev/null 2>&1 || ok=1
check "$ok" "default (not labelled) did not get it: trust is opt-in per namespace"

# ---------------------------------------------------------------------------
step "Who can read the CA key? (kubectl auth can-i)" \
  "The Secret cert-manager/internal-ca, asked as different identities."
why "with a CA issuer the key is just a Secret. Count the identities that can read it: that is the size of your CA."
for who in system:serviceaccount:cert-manager:cert-manager system:serviceaccount:cert-manager:trust-manager system:serviceaccount:default:default; do
  info "$(printf '%-55s %s' "$who" "$(can_i "$who")")"
done
ok=0; [[ "$(can_i system:serviceaccount:cert-manager:cert-manager)" == yes ]] && ok=1
check "$ok" "cert-manager can read it (it must, to sign)"
ok=0; [[ "$(can_i system:serviceaccount:cert-manager:trust-manager)" == no ]] && ok=1
check "$ok" "trust-manager cannot (its trust namespace is pki-trust, not cert-manager)"
ok=0; [[ "$(can_i system:serviceaccount:default:default)" == no ]] && ok=1
check "$ok" "an ordinary workload cannot"

# ---------------------------------------------------------------------------
step "The gateway certificate: gw.pki.lab" \
  "Certificate istio-system/gw-pki-lab -> Secret gw-pki-lab-tls (Istio reads it in phase 5/6)."
why "the LB will connect to gw.pki.lab and verify this cert against our root: the second TLS hop of flow 2."
expect_ok "Certificate gw-pki-lab is Ready" kubectl -n istio-system wait --for=condition=Ready certificate/gw-pki-lab --timeout=90s
secret_file istio-system gw-pki-lab-tls tls.crt > "$WORK/gw.crt"
secret_file istio-system gw-pki-lab-tls ca.crt > "$WORK/gw-ca.crt"
openssl x509 -in "$WORK/gw.crt" -noout -issuer -dates -ext subjectAltName,extendedKeyUsage | sed 's/^/    /'
ok=0; [[ "$(grep -c 'BEGIN CERT' "$WORK/gw.crt")" == 2 ]] && ok=1
check "$ok" "tls.crt = leaf + Internal CA (the server can send its full chain)"
ok=0; cmp -s "$WORK/gw-ca.crt" "$ROOT_CRT" && ok=1; check "$ok" "ca.crt = our root"
ok=0; openssl x509 -in "$WORK/gw.crt" -noout -text | grep -q 'ASN1 OID: prime256v1' && ok=1
check "$ok" "ECDSA P-256 key (privateKey in the Certificate spec, not the RSA default)"
ok=0; [[ "$(openssl x509 -in "$WORK/gw.crt" -noout -ext extendedKeyUsage | tail -1 | xargs)" == "TLS Web Server Authentication" ]] && ok=1
check "$ok" "EKU = serverAuth only (usages in the spec; the default would have NO EKU)"
expect_ok "Go x509: chains to OUR root, valid for gw.pki.lab" \
  x509check -roots "$ROOT_CRT" -usage server -dns gw.pki.lab "$WORK/gw.crt"
info "renewal planned at: $(kubectl -n istio-system get certificate gw-pki-lab -o jsonpath='{.status.renewalTime}') (renewBefore 8h of 24h)"

summary
