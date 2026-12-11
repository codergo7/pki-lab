#!/usr/bin/env bash
# Phase 5: Istio with OUR mesh CA.
#   MODE=plugin  phase 5A: istiod signs with the Mesh CA G1 from Secret istio-system/cacerts (plug-in CA)
#   MODE=csr     phase 5B: migrate to cert-manager istio-csr: istiod holds no CA key any more
# Doc: doc/05-mesh-identity.md
#
#   make istio          (= MODE=plugin; also rolls BACK from istio-csr, so the migration can be repeated)
#   make istio-csr      (= MODE=csr; needs phase 5A first)
#
# Idempotent (helm upgrade --install, kubectl apply). Only touches the pki-lab cluster.
set -uo pipefail
. "$(dirname "$0")/lib.sh"

MODE="${MODE:-plugin}"
export KUBECONFIG="$LAB_ROOT/.kube/config"
ISTIO_VERSION="${ISTIO_VERSION:?set by the Makefile}"
ISTIO_CSR_VERSION="${ISTIO_CSR_VERSION:?set by the Makefile}"
ISTIO_CHARTS=https://blob.istio.io/istio-release/charts
ROOT_CRT="$LAB_ROOT/pki/root/root.crt"
MESH_CRT="$LAB_ROOT/pki/mesh/mesh.crt"
MESH_KEY="$LAB_ROOT/pki/mesh/mesh.key"
K="$LAB_ROOT/k8s"
[[ -f "$LAB_ROOT/build/edge.env" ]] && . "$LAB_ROOT/build/edge.env"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pki-istio.XXXXXX")"
LOOP_PID=""
cleanup() { [[ -n "$LOOP_PID" ]] && kill "$LOOP_PID" 2>/dev/null; rm -rf "$WORK"; }
trap cleanup EXIT INT TERM

fpr() { openssl x509 -noout -fingerprint -sha256 "$@" | cut -d= -f2; }
istio_helm() { # istio_helm RELEASE CHART VALUES...
  local rel="$1" chart="$2"; shift 2
  helm upgrade --install "$rel" "$chart" --repo "$ISTIO_CHARTS" --version "$ISTIO_VERSION" -n istio-system "$@" \
    --wait --timeout 5m >/dev/null 2>"$WORK/helm.err" || { cat "$WORK/helm.err"; die "helm $rel failed"; }
}
# wl_cert NS APP: the workload cert chain Envoy is using right now -> $WORK/<app>.pem
wl_cert() {
  local pod; pod="$(kubectl -n "$1" get pod -l "app=$2" -o jsonpath='{.items[0].metadata.name}')"
  istioctl proxy-config secret "$pod" -n "$1" -o json | python3 -c '
import json, sys, base64
for s in json.load(sys.stdin)["dynamicActiveSecrets"]:
    t = s["secret"]
    if "tlsCertificate" in t:
        sys.stdout.buffer.write(base64.b64decode(t["tlsCertificate"]["certificateChain"]["inlineBytes"]))' > "$WORK/$2.pem"
}
# istiod_log: logs of the NEWEST istiod pod (right after a restart the old one may still be listed)
istiod_log() {
  local pod; pod="$(kubectl -n istio-system get pod -l app=istiod --field-selector=status.phase=Running \
    --sort-by=.metadata.creationTimestamp -o jsonpath='{.items[-1:].metadata.name}')"
  kubectl -n istio-system logs "$pod" --tail=-1 2>/dev/null
}
gw_mode() { kubectl -n istio-system get gateway pki-gw -o jsonpath='{.spec.servers[0].tls.mode}' 2>/dev/null; }
lifetime_h() { echo $(( ( $(date -d "$(openssl x509 -in "$1" -noout -enddate | cut -d= -f2)" +%s) - $(date -d "$(openssl x509 -in "$1" -noout -startdate | cut -d= -f2)" +%s) ) / 3600 )); }
restart_mesh() { # restart every workload with a sidecar + the gateway, so they get new certs
  kubectl -n istio-system rollout restart deploy/istio-ingressgateway >/dev/null
  kubectl -n app rollout restart deploy/web deploy/client >/dev/null
  kubectl -n istio-system rollout status deploy/istio-ingressgateway --timeout=180s >/dev/null
  kubectl -n app rollout status deploy/web --timeout=180s >/dev/null
  kubectl -n app rollout status deploy/client --timeout=180s >/dev/null
}
# common_checks: the mesh works, STRICT holds, the gateway answers, the workload cert is ours
common_checks() {
  local code
  code="$(kubectl -n app exec deploy/client -c curl -- curl -sS -o /dev/null -w '%{http_code}' http://web.app:8080/get 2>&1)"
  ok=0; [[ "$code" == 200 ]] && ok=1; check "$ok" "mesh: client -> web over mTLS: HTTP $code"
  # right after a restart the Service endpoints may lag (curl times out, exit 28): retry until we see the reset
  local out=""
  for _ in 1 2 3 4 5; do
    out="$(kubectl -n legacy exec deploy/curl -- curl -sS --max-time 5 http://web.app:8080/get 2>&1)" && break
    grep -Eq 'Connection reset by peer|Recv failure' <<<"$out" && break
    sleep 3
  done
  ok=0; grep -Eq 'Connection reset by peer|Recv failure' <<<"$out" && ok=1
  check "$ok" "STRICT: legacy (no sidecar) -> web is refused: ${out##*curl: }"
  if [[ -n "${BRIDGE_IP:-}" ]]; then
    code="$(curl -sS -o /dev/null -w '%{http_code}' --cacert "$ROOT_CRT" --resolve "gw.pki.lab:443:$BRIDGE_IP" https://gw.pki.lab/get 2>&1)"
    if [[ "$(gw_mode)" == MUTUAL ]]; then
      # phase 6: the gateway wants a client cert; the full path is checked by the LB (app.pki.lab)
      code="$(curl -sS -o /dev/null -w '%{http_code}' --cacert "$ROOT_CRT" --resolve "app.pki.lab:443:$VM_IP" https://app.pki.lab/get 2>&1)"
      ok=0; [[ "$code" == 200 ]] && ok=1; check "$ok" "laptop -> LB -> gateway (MUTUAL, phase 6) -> web: HTTP $code"
    else
      ok=0; [[ "$code" == 200 ]] && ok=1; check "$ok" "laptop -> gateway (gw.pki.lab, Internal CA cert) -> web: HTTP $code"
    fi
  fi
  wl_cert app web
  openssl x509 -in "$WORK/web.pem" -noout -issuer -dates -ext subjectAltName | sed 's/^/    /'
  ok=0; openssl x509 -in "$WORK/web.pem" -noout -ext subjectAltName | grep -q 'URI:spiffe://pki.lab/ns/app/sa/web' && ok=1
  check "$ok" "workload identity: spiffe://pki.lab/ns/app/sa/web"
  expect_ok "workload cert chains to OUR root (Go x509, chain as sent by Envoy)" x509check -roots "$ROOT_CRT" -usage any "$WORK/web.pem"
  local want="$ROOT_CRT" wname="our root"
  if [[ "$MODE" == csr ]] && [[ "$(kubectl -n istio-system get secret istio-root-ca -o jsonpath='{.data.ca\.pem}' 2>/dev/null | base64 -d | fpr)" == "$(fpr -in "$MESH_CRT")" ]]; then
    want="$MESH_CRT"; wname="Mesh CA G1 (narrow anchor, phase 7)"
  fi
  local a=""
  for _ in $(seq 1 20); do a="$(kubectl -n app get configmap istio-ca-root-cert -o jsonpath='{.data.root-cert\.pem}' | fpr)"; [[ "$a" == "$(fpr -in "$want")" ]] && break; sleep 2; done
  ok=0; [[ "$a" == "$(fpr -in "$want")" ]] && ok=1
  check "$ok" "mesh trust anchor (ConfigMap app/istio-ca-root-cert) = $wname"
}

echo "${B}PKI lab: Istio $ISTIO_VERSION with our Mesh CA (MODE=$MODE)${R}"

# ---------------------------------------------------------------------------
step "Preflight"
why "Istio needs the Mesh CA (ceremony), cert-manager + the gateway cert (phase 4) and a pinned istioctl."
kubectl -n istio-system get certificate gw-pki-lab >/dev/null 2>&1 || die "run 'make certmanager' first"
[[ -x "$LAB_ROOT/bin/istioctl" ]] || die "bin/istioctl missing: run 'make tools-istio'"
ok=0; [[ "$(istioctl version --remote=false 2>/dev/null)" == *"$ISTIO_VERSION"* ]] && ok=1
check "$ok" "istioctl $(istioctl version --remote=false 2>/dev/null | awk '{print $NF}') (pinned, in ./bin)"
expect_ok "Mesh CA chains to our root" openssl verify -CAfile "$ROOT_CRT" "$MESH_CRT"

if [[ "$MODE" == plugin ]]; then
# ===========================================================================
step "The plug-in CA: Secret istio-system/cacerts" \
  "ca-cert.pem = Mesh CA G1, ca-key.pem = its key, root-cert.pem = our root, cert-chain.pem = Mesh CA G1."
why "without cacerts istiod generates its own self-signed root; with it, every SPIFFE identity chains to OUR root."
info "${DIM}cert-chain.pem holds only the intermediate: Istio 1.32 appends root-cert.pem itself (with the root in both, Envoy sends it twice).${R}"
# create only if missing: an apply without the label would remove phase 4's pki-lab.io/trust=enabled (3-way merge)
kubectl get namespace istio-system >/dev/null 2>&1 || kubectl create namespace istio-system >/dev/null
kubectl -n istio-system create secret generic cacerts \
  --from-file=ca-cert.pem="$MESH_CRT" --from-file=ca-key.pem="$MESH_KEY" \
  --from-file=root-cert.pem="$ROOT_CRT" --from-file=cert-chain.pem="$MESH_CRT" \
  --dry-run=client -o yaml | kubectl apply -f - >/dev/null
ok=0; kubectl -n istio-system get secret cacerts >/dev/null 2>&1 && ok=1; check "$ok" "Secret cacerts exists"

# ---------------------------------------------------------------------------
step "Install Istio: base, istiod (trustDomain pki.lab), ingress gateway (NodePort 30443)" \
  "Helm charts from $ISTIO_CHARTS (the old storage.googleapis.com repo answers 403)."
why "istiod is the control plane AND, in this mode, the CA: it signs each sidecar's CSR after checking its ServiceAccount token."
rolled_back=0
if helm -n istio-system status cert-manager-istio-csr >/dev/null 2>&1; then
  info "${YELLOW}istio-csr is installed: rolling back to the plug-in CA${R}"
  rolled_back=1
fi
istio_helm istio-base base --set defaultRevision=default
istio_helm istiod istiod -f "$K/istio/istiod-plugin.yaml"
if (( rolled_back )); then
  helm -n istio-system uninstall cert-manager-istio-csr >/dev/null 2>&1
  kubectl -n istio-system delete secret istiod-tls istio-root-ca --ignore-not-found >/dev/null
  kubectl -n istio-system rollout restart deploy/istiod >/dev/null
  kubectl -n istio-system rollout status deploy/istiod --timeout=180s >/dev/null
fi
istio_helm istio-ingressgateway gateway -f "$K/istio/gateway-values.yaml"
ok=0
for _ in $(seq 1 20); do
  istiod_log | grep -F 'Use root cert from etc/cacerts/root-cert.pem' >/dev/null && { ok=1; break; }
  sleep 2
done
check "$ok" "istiod log: 'Use root cert from etc/cacerts/root-cert.pem' (plug-in CA active)"

# ---------------------------------------------------------------------------
step "Workloads and policy" \
  "app: web + client WITH sidecars; legacy: curl + openssl WITHOUT. Mesh-wide STRICT; Gateway pki-gw (SIMPLE, or MUTUAL once phase 6 ran) -> web."
why "STRICT means a sidecar only accepts mTLS from a mesh identity; anything else is reset at the TCP level."
kubectl apply -f "$K/apps/apps.yaml" >/dev/null
kubectl apply -f "$K/istio/mesh-policy.yaml" >/dev/null
if [[ "$(gw_mode)" == MUTUAL ]]; then
  info "${DIM}Gateway pki-gw is MUTUAL (phase 6 is active): left as it is${R}"
else
  kubectl apply -f "$K/istio/gateway-simple.yaml" >/dev/null
fi
(( rolled_back )) && restart_mesh
for d in app/web app/client legacy/curl legacy/openssl; do kubectl -n "${d%/*}" rollout status "deploy/${d#*/}" --timeout=180s >/dev/null; done
# Istio 1.32 injects a NATIVE sidecar: istio-proxy is an init container with restartPolicy Always
ok=0; [[ "$(kubectl -n app get pod -l app=web -o jsonpath='{.items[0].spec.initContainers[?(@.name=="istio-proxy")].restartPolicy}')" == Always ]] && ok=1
check "$ok" "web has an istio-proxy sidecar (a native sidecar: init container, restartPolicy Always)"
ok=0; [[ "$(kubectl -n legacy get pod -l app=curl -o jsonpath='{.items[0].spec.containers[*].name}')" != *istio-proxy* ]] && ok=1
check "$ok" "legacy/curl has no sidecar"

# ---------------------------------------------------------------------------
step "Checks: who signed, and does it work?"
why "the end state of phase 5A: istiod signs with OUR intermediate, 24 h workload certs, STRICT everywhere."
common_checks
ok=0; openssl x509 -in "$WORK/web.pem" -noout -issuer | grep -q 'Mesh CA G1' && ok=1; check "$ok" "issuer: PKI Lab Mesh CA G1"
h="$(lifetime_h "$WORK/web.pem")"; ok=0; (( h >= 23 && h <= 25 )) && ok=1
check "$ok" "lifetime ${h} h (Istio's default 24 h; notBefore backdated 2 min)"
ok=0; [[ "$(grep -c 'BEGIN CERT' "$WORK/web.pem")" == 3 ]] && ok=1
check "$ok" "Envoy sends leaf + Mesh CA + root (3 certs)"

else
# ===========================================================================
step "Where the mesh CA key goes: Secret cert-manager/mesh-ca, ClusterIssuer mesh-ca" \
  "Same Mesh CA G1 as in phase 5A (no trust change for running workloads). istiod will not see this key."
why "istio-csr moves signing out of istiod: the key now lives where only cert-manager can read it."
kubectl -n istio-system get secret cacerts >/dev/null 2>&1 || kubectl -n istio-system get certificate istiod >/dev/null 2>&1 \
  || die "phase 5A is not installed: run 'make istio' first"
kubectl -n cert-manager create secret generic mesh-ca \
  --from-file=tls.crt="$MESH_CRT" --from-file=tls.key="$MESH_KEY" --from-file=ca.crt="$ROOT_CRT" \
  --dry-run=client -o yaml | kubectl apply -f - >/dev/null
printf 'apiVersion: cert-manager.io/v1\nkind: ClusterIssuer\nmetadata: {name: mesh-ca}\nspec: {ca: {secretName: mesh-ca}}\n' | kubectl apply -f - >/dev/null
expect_ok "ClusterIssuer mesh-ca is Ready" kubectl wait --for=condition=Ready clusterissuer/mesh-ca --timeout=60s
# The mesh trust anchor (what istio-csr pins and Istio distributes as root-cert.pem):
#   root  Root R1 (phase 5 default; every CA under R1 can then mint mesh identities, see demo-mesh step 6)
#   mesh  Mesh CA G1 only (the phase 7 fix: make demo-lifecycle). A rerun keeps whatever is active,
#         unless MESH_ANCHOR is set explicitly.
cur_anchor="$(kubectl -n istio-system get secret istio-root-ca -o jsonpath='{.data.ca\.pem}' 2>/dev/null | base64 -d | fpr 2>/dev/null)"
if [[ -z "${MESH_ANCHOR:-}" ]]; then
  if [[ -n "$cur_anchor" && "$cur_anchor" != "$(fpr -in "$ROOT_CRT")" ]]; then MESH_ANCHOR=keep; else MESH_ANCHOR=root; fi
fi
case "$MESH_ANCHOR" in
  root) kubectl -n istio-system create secret generic istio-root-ca --from-file=ca.pem="$ROOT_CRT" --dry-run=client -o yaml | kubectl apply -f - >/dev/null ;;
  mesh) kubectl -n istio-system create secret generic istio-root-ca --from-file=ca.pem="$MESH_CRT" --dry-run=client -o yaml | kubectl apply -f - >/dev/null ;;
  keep) info "${DIM}mesh anchor: keeping the narrowed anchor from phase 7 (MESH_ANCHOR=root to reset)${R}" ;;
  *) die "MESH_ANCHOR must be root or mesh" ;;
esac

# ---------------------------------------------------------------------------
step "Install istio-csr $ISTIO_CSR_VERSION in istio-system" \
  "Its gRPC serving cert is cert-manager-istio-csr.ISTIO-SYSTEM.svc, signed by the Mesh CA."
why "the Mesh CA's name constraints only allow DNS names under istio-system.svc: in the usual namespace cert-manager, sidecars would refuse istio-csr."
helm upgrade --install cert-manager-istio-csr oci://quay.io/jetstack/charts/cert-manager-istio-csr --version "$ISTIO_CSR_VERSION" \
  -n istio-system -f "$K/istio/istio-csr.yaml" --wait --timeout 5m >/dev/null 2>"$WORK/err" || { cat "$WORK/err"; die "istio-csr install failed"; }
expect_ok "Certificate istio-system/istiod (istiod's serving cert, from istio-csr) is Ready" \
  kubectl -n istio-system wait --for=condition=Ready certificate/istiod --timeout=90s

# ---------------------------------------------------------------------------
step "Switch istiod to istio-csr, under traffic" \
  "A loop in the (old) client pod calls web every 0.5 s while istiod is upgraded, cacerts is deleted and web + gateway restart."
why "the root does not change, so old certs (Mesh CA via istiod) and new certs (Mesh CA via istio-csr) trust each other."
kubectl -n app exec deploy/client -c curl -- sh -c 'rm -f /tmp/stop /tmp/fails; ok=0; bad=0; end=$(( $(date +%s) + 600 ));
  while [ $(date +%s) -lt $end ] && [ ! -f /tmp/stop ]; do
    if curl -s -o /dev/null -f --max-time 2 http://web.app:8080/get; then ok=$((ok+1));
    else bad=$((bad+1)); echo "$(date -u +%T) $(curl -s -o /dev/null -w "%{http_code} %{errormsg}" --max-time 2 http://web.app:8080/get)" >> /tmp/fails; fi
    echo "$ok $bad" > /tmp/count; sleep 0.5; done' >/dev/null 2>&1 &
LOOP_PID=$!
sleep 3
mark() { info "${DIM}$(date -u +%T)${R} $1"; }
mark "helm upgrade istiod -f k8s/istio/istiod-csr.yaml   (ENABLE_CA_SERVER=false, caAddress=istio-csr)"
istio_helm istiod istiod -f "$K/istio/istiod-csr.yaml"
mark "kubectl -n istio-system delete secret cacerts"
kubectl -n istio-system delete secret cacerts --ignore-not-found >/dev/null
sleep 10
mark "restart gateway (new cert from istio-csr)"
kubectl -n istio-system rollout restart deploy/istio-ingressgateway >/dev/null
kubectl -n istio-system rollout status deploy/istio-ingressgateway --timeout=180s >/dev/null
mark "restart web (new cert from istio-csr)"
kubectl -n app rollout restart deploy/web >/dev/null
kubectl -n app rollout status deploy/web --timeout=180s >/dev/null
mark "done"
sleep 5
kubectl -n app exec deploy/client -c curl -- touch /tmp/stop 2>/dev/null
sleep 2
read -r okc badc < <(kubectl -n app exec deploy/client -c curl -- cat /tmp/count 2>/dev/null)
kubectl -n app exec deploy/client -c curl -- cat /tmp/fails 2>/dev/null | sed "s/^/  ${RED}failed at /;s/\$/${R}/"
kill "$LOOP_PID" 2>/dev/null; LOOP_PID=""
ok=0; [[ -n "${okc:-}" && "${badc:-x}" == 0 ]] && ok=1
check "$ok" "no failed request during the switch (${okc:-?} ok, ${badc:-?} failed)"
kubectl -n app rollout restart deploy/client >/dev/null
kubectl -n app rollout status deploy/client --timeout=180s >/dev/null

# ---------------------------------------------------------------------------
step "Checks: istiod holds no CA key, the mesh still works"
why "the end state of phase 5B: istio-csr + cert-manager sign, istiod only distributes config."
env_val="$(kubectl -n istio-system get deploy istiod -o jsonpath='{.spec.template.spec.containers[0].env[?(@.name=="ENABLE_CA_SERVER")].value}')"
ok=0; [[ "$env_val" == false ]] && ok=1; check "$ok" "istiod: ENABLE_CA_SERVER=$env_val"
ok=0; kubectl -n istio-system get secret cacerts >/dev/null 2>&1 || ok=1; check "$ok" "Secret istio-system/cacerts is gone"
# Honest finding: the istiod chart grants get/watch/list on Secrets in ALL namespaces (multicluster,
# gateway credentials), unconditionally. istiod no longer USES a CA key, but it can still READ one.
ok=0; [[ "$(kubectl auth can-i get secret/mesh-ca -n cert-manager --as=system:serviceaccount:istio-system:istiod 2>/dev/null)" == yes ]] && ok=1
check "$ok" "finding: istiod can still READ Secret cert-manager/mesh-ca (its ClusterRole reads Secrets cluster-wide)"
info "${DIM}So a CA key stored as a Kubernetes Secret is readable by istiod either way; keep it outside (step-issuer, Vault, KMS).${R}"
# (grep without -q: with pipefail, grep -q exits early and kubectl's SIGPIPE fails the pipeline)
ok=0
for _ in $(seq 1 20); do
  istiod_log | grep -F 'var/run/secrets/istiod/tls/tls.crt' >/dev/null && { ok=1; break; }
  sleep 2
done
check "$ok" "istiod serves with the cert from istio-csr (/var/run/secrets/istiod/tls)"
common_checks
ok=0; openssl x509 -in "$WORK/web.pem" -noout -issuer | grep -q 'Mesh CA G1' && ok=1; check "$ok" "issuer: still PKI Lab Mesh CA G1"
h="$(lifetime_h "$WORK/web.pem")"; ok=0; (( h == 1 )) && ok=1
check "$ok" "lifetime ${h} h (istio-csr's default, was 24 h with istiod)"
fi

summary
