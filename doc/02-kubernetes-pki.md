# 02: Kubernetes' own PKI (kind with our CA)

Run it:
- `make cluster` creates the cluster. Script: [scripts/cluster.sh](../scripts/cluster.sh).
- `make demo-k8s-pki` runs the guided tour. Script: [scripts/demo-k8s-pki.sh](../scripts/demo-k8s-pki.sh).

## Can kind use a CA signed by our root? Yes

kubeadm has one simple rule: **if `ca.crt` and `ca.key` already exist in `/etc/kubernetes/pki`, use them and
do not generate a CA.** kind runs `kubeadm init` inside the node container. So we only need to put our files
there before kubeadm runs, which is what `extraMounts` does ([kind/pki-lab.yaml.tpl](../kind/pki-lab.yaml.tpl)):

```yaml
extraMounts:
  - hostPath: <lab>/pki/kubernetes/kubernetes.crt
    containerPath: /etc/kubernetes/pki/ca.crt
  - hostPath: <lab>/pki/kubernetes/kubernetes.key
    containerPath: /etc/kubernetes/pki/ca.key
```

`make cluster` checks the result. The node's `ca.crt`, the kubeconfig's `certificate-authority-data`
and the issuer of the apiserver cert are all `PKI Lab Kubernetes CA G1`, and that chains to `PKI Lab Root CA R1`.

The etcd CA and the front-proxy CA are **not** pre-placed. kubeadm generates them self-signed, and we keep them that way on purpose (see below).

## The first attempt failed, and that was the most useful result

The first version of the Kubernetes CA allowed node IPs in `172.16.0.0/12`, the usual Docker range.
On this laptop, the shared `kind` network is `192.168.16.0/20`. kubeadm happily signed an apiserver cert with
`IP:192.168.16.3`, because **signing does not check name constraints. Only verifying does.** Then every client refused it:

```
curl:    SSL certificate problem: permitted subtree violation
kubectl: tls: failed to verify certificate: x509: a root or intermediate certificate is not authorized
         to sign for this name: IP address "192.168.16.3" is not permitted by any constraint
openssl: error 47 at 0 depth lookup: permitted subtree violation
```

`kind create cluster` then timed out in `wait-control-plane` without showing the real reason. You need `--retain` and
a look inside the node to see it.

**The fix:** don't loosen the constraint; make reality fit the policy.
- The lab creates its own Docker network `pki-lab` with a **fixed** subnet `172.30.0.0/24`. kind uses it through
  `KIND_EXPERIMENTAL_DOCKER_NETWORK=pki-lab`.
- The CA allows exactly that subnet.
- As a side effect, the lab is separated from other kind clusters on the shared `kind` network.

**Lesson for the talk:** name constraints are policy you sign *offline*, for a network you configure *later*.
Write down the address plan before the ceremony.

## Four trust domains

| Trust domain | Signs | Trusted by (flag) | Here |
| --- | --- | --- | --- |
| **Cluster CA** (`ca`) | apiserver serving, all client certs (admin, scheduler, controller-manager, kubelets), CSR API | apiserver `--client-ca-file`, kubeconfigs | **our** Kubernetes CA G1 |
| **etcd CA** | etcd server/peer, apiserver→etcd client | etcd `--trusted-ca-file`, apiserver `--etcd-cafile` | kubeadm, self-signed, 10 y |
| **front-proxy CA** | `front-proxy-client`, the aggregation layer | apiserver `--requestheader-client-ca-file` | kubeadm, self-signed, 10 y |
| **SA key** (no CA) | ServiceAccount JWTs | apiserver `--service-account-key-file`, OIDC discovery/JWKS | `sa.key`, RSA |

The demo proves why they are separate:

- **etcd** refuses a cluster-CA client cert: `tlsv1 alert unknown ca`. Every kubelet has a cluster-CA cert,
  so if etcd trusted the cluster CA, a stolen node cert could read every Secret in the cluster.
- **front-proxy:** a request with a front-proxy cert and `X-Remote-User: mallory`, `X-Remote-Group: system:masters`
  is authenticated as **mallory, cluster-admin**. The apiserver believes these headers. The same headers sent with
  the admin cert are ignored. If the cluster CA could sign front-proxy certs, every holder of a cluster cert could become anyone.

## The cluster CA key is cluster-admin

Kubernetes takes the user from the cert's **CN** and the groups from **O**. A cert we sign on the laptop with
`pki/kubernetes/kubernetes.key` for `CN=mallory, O=system:masters` can list the Secrets in `kube-system`.
There is no registry of issued certs and **no revocation**. So:

- `ca.key` deserves the same protection as etcd itself.
- Prefer the **CSR API** with short `expirationSeconds` to signing with the key by hand.
- The same subject signed by the **mesh** CA, which chains to the same root, gets `401 Unauthorized`.
  This is the "narrowest anchor" from [doc 01](01-hierarchy-and-ceremony.md), proven live: `--client-ca-file` is the
  intermediate, not the root.

## The missing intermediate, live

The apiserver sends **only its leaf**. So:

| Client trust store | Result |
| --- | --- |
| `root.crt` | `unable to get local issuer certificate (20)` |
| `kubernetes-chain.pem` (intermediate + root) | OK |
| `kubernetes.crt` (intermediate only) | OK: curl and Go accept any CA in the store as an anchor (partial chain) |

This is why kubeconfigs hold the **intermediate** as `certificate-authority-data`. With a self-signed kubeadm CA you
never notice this. With a real hierarchy you do.

## Kubelets

| Cert | Issuer | How it is renewed |
| --- | --- | --- |
| Client `kubelet-client-current.pem` (`CN=system:node:<node>`, `O=system:nodes`) | **our** Kubernetes CA, via the CSR API (TLS bootstrap on the worker) | automatic rotation; the file is a symlink to a dated file |
| Serving `kubelet.crt` | **self-signed** by the kubelet (`<node>-ca@<timestamp>`) | not rotated, not verified |

**Finding:** the apiserver has no `--kubelet-certificate-authority`, so it does not verify kubelets
when it serves `kubectl logs/exec/port-forward`. This is kind's and kubeadm's default.
The production fix:
- set `serverTLSBootstrap: true` in the kubelet config, so serving certs come from the CSR API;
- approve those CSRs (they are **not** auto-approved; an approver is needed);
- set `--kubelet-certificate-authority=ca.crt`.

## The CSR API

The demo has `alice` request a 1-hour client cert (`signerName: kubernetes.io/kube-apiserver-client`).
An admin approves it, and kube-controller-manager signs it with our CA (`--cluster-signing-cert-file`). Observed:
- **`notBefore` is 5 minutes in the past.** The signer backdates it to tolerate clock skew between machines. Keep this in mind for the clock-skew demo in phase 7.
- `expirationSeconds: 3600` is honoured: the cert runs from 5 minutes ago to 60 minutes from now.
- **Deleting the CSR does not revoke the cert.** alice is still authenticated afterwards. Kubernetes has no CRL and no OCSP.
  The defences are short lifetimes, RBAC, or rotating the CA.

## Service-account tokens

These are not certificates. They are RS256 JWTs signed by `sa.key`. Verifiers get the public key from
`/.well-known/openid-configuration` → `/openid/v1/jwks`. Issuer: `https://kubernetes.default.svc.cluster.local`.
This is the fourth trust domain, and the bridge to workload identity: Istio uses these tokens when a sidecar asks for its certificate (phase 5).

## Rotating the cluster CA (explained, not demoed)

`kubeadm certs renew` renews **leaf** certs only. Changing the CA itself means:
1. distribute a bundle with the old and new CA to every verifier (`--client-ca-file`, kubeconfigs, the `kube-root-ca.crt` ConfigMap);
2. re-issue every leaf with the new CA (apiserver, controller-manager, scheduler, kubelets, admin kubeconfigs);
3. remove the old CA from the bundles.

That takes three restarts of the control plane and every kubelet. It is why the Kubernetes CA got 2 years, and why its
key is **not** something to put in cert-manager.

## Try it yourself

```bash
export KUBECONFIG=$PWD/.kube/config
docker exec pki-lab-control-plane kubeadm certs check-expiration
openssl s_client -connect $(kubectl config view -o jsonpath='{.clusters[0].cluster.server}' | sed 's#https://##') -showcerts </dev/null
kubectl get csr
```
