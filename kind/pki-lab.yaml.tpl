# kind cluster for the PKI lab. Rendered by scripts/cluster.sh into build/kind-pki-lab.yaml
# (kind needs absolute host paths, so ${LAB_ROOT} is filled in).
#
# The two extraMounts put OUR Kubernetes intermediate (pki/kubernetes) where kubeadm
# looks for the cluster CA. kubeadm's rule: if ca.crt AND ca.key already exist, use
# them instead of generating a self-signed CA ("Using existing ca certificate authority").
# The etcd CA and the front-proxy CA are NOT pre-placed: kubeadm generates those, on purpose.
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
name: pki-lab
networking:
  ipFamily: ipv4
nodes:
  - role: control-plane
    image: ${K8S_NODE_IMAGE}
    extraMounts:
      - hostPath: ${LAB_ROOT}/pki/kubernetes/kubernetes.crt
        containerPath: /etc/kubernetes/pki/ca.crt
        readOnly: true
      - hostPath: ${LAB_ROOT}/pki/kubernetes/kubernetes.key
        containerPath: /etc/kubernetes/pki/ca.key
        readOnly: true
    # Istio ingress gateway (NodePort 30443) reachable from the LB VM.
    # Phase 2 binds 127.0.0.1; phase 3 re-renders with the multipass bridge IP.
    extraPortMappings:
      - containerPort: 30443
        hostPort: 443
        listenAddress: "${GATEWAY_LISTEN}"
        protocol: TCP
  - role: worker
    image: ${K8S_NODE_IMAGE}
