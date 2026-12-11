#!/usr/bin/env bash
# Create the kind cluster "pki-lab" whose cluster CA is OUR Kubernetes intermediate.
# Doc: doc/02-kubernetes-pki.md
#
#   make cluster              (AUTO=1: no pauses)
#
# Idempotent: an existing cluster is kept if its CA is ours; otherwise the script stops
# and tells you (it never deletes a cluster on its own). Only touches the cluster
# "pki-lab" and the Docker network "pki-lab"; other clusters (kind, cka, ...) are not used.
set -uo pipefail
. "$(dirname "$0")/lib.sh"

CLUSTER="${CLUSTER:-pki-lab}"
NETWORK="${NETWORK:-pki-lab}"
SUBNET="${SUBNET:-172.30.0.0/24}"
# The gateway NodePort is published on the host's multipass bridge IP, so the LB VM can reach it.
# Known after 'make edge' (build/edge.env); before that, loopback only.
[[ -f "$LAB_ROOT/build/edge.env" ]] && . "$LAB_ROOT/build/edge.env"
GATEWAY_LISTEN="${GATEWAY_LISTEN:-${BRIDGE_IP:-127.0.0.1}}"
DNS_IP=172.30.0.53
K8S_NODE_IMAGE="${K8S_NODE_IMAGE:?set by the Makefile}"
export KUBECONFIG="$LAB_ROOT/.kube/config"
CP="$CLUSTER-control-plane"
K8S_CRT="$LAB_ROOT/pki/kubernetes/kubernetes.crt"
ROOT_CRT="$LAB_ROOT/pki/root/root.crt"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pki-cluster.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT INT TERM

fp() { openssl x509 -in "$1" -noout -fingerprint -sha256 | cut -d= -f2; }

echo "${B}PKI lab: kind cluster '$CLUSTER' with our Kubernetes CA${R}"

# ---------------------------------------------------------------------------
step "Preflight" "The ceremony must have run: kind mounts pki/kubernetes/kubernetes.{crt,key} into the node."
why "kubeadm only reuses a CA when BOTH ca.crt and ca.key exist before 'kubeadm init'."
[[ -f "$K8S_CRT" && -f "${K8S_CRT%.crt}.key" ]] || die "run 'make ceremony' first"
for c in docker kind kubectl openssl envsubst; do command -v "$c" >/dev/null || die "missing: $c"; done
expect_ok "Kubernetes CA chains to our root" openssl verify -CAfile "$ROOT_CRT" "$K8S_CRT"

# ---------------------------------------------------------------------------
step "A Docker network with a fixed subnet: $NETWORK ($SUBNET)" \
  "kind normally uses the shared network 'kind'. Its subnet is picked by Docker and differs per laptop."
why "our Kubernetes CA may only sign node IPs in $SUBNET (name constraints). A fixed subnet keeps policy and reality in sync."
if docker network inspect "$NETWORK" >/dev/null 2>&1; then
  have="$(docker network inspect "$NETWORK" -f '{{range .IPAM.Config}}{{.Subnet}} {{end}}' | xargs)"
  info "network exists: $have"
else
  show_cmd "docker network create --subnet $SUBNET $NETWORK"
  docker network create --driver bridge --subnet "$SUBNET" \
    -o com.docker.network.bridge.enable_ip_masquerade=true "$NETWORK" >/dev/null || die "network create failed"
  have="$SUBNET"
fi
ok=0; [[ "$have" == "$SUBNET" ]] && ok=1
check "$ok" "network $NETWORK has exactly subnet $SUBNET"
ok=0; openssl x509 -in "$K8S_CRT" -noout -ext nameConstraints | grep -q "IP:${SUBNET%/*}/255.255.255.0" && ok=1
check "$ok" "the Kubernetes CA's name constraints permit $SUBNET"

# ---------------------------------------------------------------------------
step "Create the cluster (or keep it)" \
  "KIND_EXPERIMENTAL_DOCKER_NETWORK=$NETWORK tells kind to use our network." \
  "extraMounts place ca.crt + ca.key at /etc/kubernetes/pki before kubeadm runs."
why "kubeadm's rule: an existing CA is used, not replaced. So the whole cluster PKI hangs off our hierarchy."
mkdir -p "$LAB_ROOT/build" "$LAB_ROOT/.kube"
LAB_ROOT="$LAB_ROOT" K8S_NODE_IMAGE="$K8S_NODE_IMAGE" GATEWAY_LISTEN="$GATEWAY_LISTEN" \
  envsubst < "$LAB_ROOT/kind/pki-lab.yaml.tpl" > "$LAB_ROOT/build/kind-$CLUSTER.yaml"
if kind get clusters 2>/dev/null | grep -qx "$CLUSTER"; then
  have="$(docker port "$CP" 30443/tcp 2>/dev/null | head -1)"
  if [[ "$have" != "$GATEWAY_LISTEN:443" ]]; then
    echo "  ${YELLOW}The cluster publishes the gateway on '${have:-nothing}', wanted $GATEWAY_LISTEN:443.${R}"
    echo "  ${YELLOW}kind cannot change port mappings of a running cluster: 'make cluster-delete && make cluster'.${R}"
  fi
  info "cluster exists, keeping it"
  kind export kubeconfig --name "$CLUSTER" --kubeconfig "$KUBECONFIG" >/dev/null 2>&1
else
  show_cmd "KIND_EXPERIMENTAL_DOCKER_NETWORK=$NETWORK kind create cluster --config build/kind-$CLUSTER.yaml --kubeconfig .kube/config"
  if ! KIND_EXPERIMENTAL_DOCKER_NETWORK="$NETWORK" kind create cluster \
        --config "$LAB_ROOT/build/kind-$CLUSTER.yaml" --kubeconfig "$KUBECONFIG" 2>"$WORK/kind.log"; then
    tail -5 "$WORK/kind.log"; die "kind create cluster failed (see above)"
  fi
fi
chmod 600 "$KUBECONFIG"
expect_ok "all nodes Ready" kubectl wait --for=condition=Ready nodes --all --timeout=180s

# ---------------------------------------------------------------------------
step "Is the cluster CA really ours?" "Compare the CA inside the node with pki/kubernetes/kubernetes.crt."
why "trust, but verify: a silent fallback to a self-signed CA would make every later demo misleading."
docker cp "$CP:/etc/kubernetes/pki/ca.crt" "$WORK/node-ca.crt" >/dev/null
ok=0; [[ "$(fp "$WORK/node-ca.crt")" == "$(fp "$K8S_CRT")" ]] && ok=1
check "$ok" "node ca.crt == our Kubernetes CA ($(fp "$K8S_CRT" | cut -c1-23)...)"
kubectl config view --raw -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' | base64 -d > "$WORK/kubeconfig-ca.crt"
ok=0; [[ "$(fp "$WORK/kubeconfig-ca.crt")" == "$(fp "$K8S_CRT")" ]] && ok=1
check "$ok" "kubeconfig trusts the same CA (certificate-authority-data)"
docker cp "$CP:/etc/kubernetes/pki/apiserver.crt" "$WORK/apiserver.crt" >/dev/null
expect_ok "apiserver cert chains to OUR root (openssl)" \
  openssl verify -CAfile "$ROOT_CRT" -untrusted "$K8S_CRT" -purpose sslserver "$WORK/apiserver.crt"
expect_ok "apiserver cert chains to OUR root (Go, as kubectl does)" \
  x509check -roots "$ROOT_CRT" -inter "$K8S_CRT" -usage server "$WORK/apiserver.crt"
info "node IP: $(docker inspect "$CP" -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}')"
expect_ok "kubectl talks to the apiserver over verified TLS" kubectl get --raw /readyz


# ---------------------------------------------------------------------------
step "Cluster DNS: forward pki.lab to the lab DNS ($DNS_IP)" \
  "Pods must resolve ext.pki.lab (phase 6) and ca.pki.lab like the VM does."
why "a pod verifies a server name too; without the lab zone, names of services outside the cluster do not resolve."
docker inspect pki-dns >/dev/null 2>&1 || info "${YELLOW}pki-dns is not running yet ('make edge'); the forward will work once it is${R}"
if ! kubectl -n kube-system get configmap coredns -o jsonpath='{.data.Corefile}' | grep -q '^pki.lab:53'; then
  kubectl -n kube-system get configmap coredns -o jsonpath='{.data.Corefile}' > "$WORK/Corefile"
  printf '\npki.lab:53 {\n    errors\n    cache 30\n    forward . %s\n}\n' "$DNS_IP" >> "$WORK/Corefile"
  kubectl -n kube-system create configmap coredns --from-file=Corefile="$WORK/Corefile" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  kubectl -n kube-system rollout restart deployment coredns >/dev/null
  kubectl -n kube-system rollout status deployment coredns --timeout=90s >/dev/null
fi
ok=0; kubectl -n kube-system get configmap coredns -o jsonpath='{.data.Corefile}' | grep -q '^pki.lab:53' && ok=1
check "$ok" "cluster CoreDNS has a pki.lab block forwarding to $DNS_IP"
if docker inspect pki-dns >/dev/null 2>&1; then
  ip="$(kubectl run dnsprobe --rm -i --restart=Never --quiet --image=busybox:1.37 -- nslookup app.pki.lab 2>/dev/null | awk '/^Address/ && $2 !~ /#53$/ {print $2}' | tail -1)"
  ok=0; [[ -n "$ip" && "$ip" == "${VM_IP:-none}" ]] && ok=1
  check "$ok" "a pod resolves app.pki.lab -> ${ip:-nothing} (the LB VM)"
fi
ok=0; [[ "$(docker port "$CP" 30443/tcp 2>/dev/null | head -1)" == "$GATEWAY_LISTEN:443" ]] && ok=1
check "$ok" "gateway NodePort 30443 published on $GATEWAY_LISTEN:443 (reachable from the LB VM)"

summary
