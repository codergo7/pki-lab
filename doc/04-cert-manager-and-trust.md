# 04: cert-manager, trust-manager and the gateway certificate

Run it:
- `make certmanager` installs and configures everything. Script: [scripts/certmanager.sh](../scripts/certmanager.sh).
- `make demo-certmanager` runs the guided demo. Script: [scripts/demo-certmanager.sh](../scripts/demo-certmanager.sh).

Manifests:
- [k8s/cert-manager/](../k8s/cert-manager/): Helm values and the ClusterIssuer;
- [k8s/trust/](../k8s/trust/): Helm values and the Bundle;
- [k8s/gateway/gateway-cert.yaml](../k8s/gateway/gateway-cert.yaml): the gateway certificate.

## What is installed

| Component | Version | Namespace | Job |
| --- | --- | --- | --- |
| cert-manager | v1.21.3 | `cert-manager` | Certificate → key + CSR → signed by an issuer → Secret; renews it |
| ClusterIssuer `internal-ca` | type CA | – | Signs with **PKI Lab Internal CA G1** (Secret `cert-manager/internal-ca`) |
| trust-manager | v0.26.0 | `cert-manager`, trust namespace **`pki-trust`** | Copies our root into namespaces that opt in |
| Bundle `pki-lab-roots` | `trust.cert-manager.io/v1alpha1` | cluster-scoped | Source: ConfigMap `pki-trust/pki-lab-root`. Target: ConfigMap `pki-lab-roots` in namespaces labelled `pki-lab.io/trust=enabled` |
| Certificate `gw-pki-lab` | – | `istio-system` | `gw.pki.lab`, ECDSA P-256, serverAuth, 24 h, renewed 8 h before expiry → Secret `gw-pki-lab-tls` |

## CA issuer vs step-issuer: the choice made in phase 0

| | **CA issuer** (used here) | step-issuer → step-ca |
| --- | --- | --- |
| Where the Internal CA key lives | A Secret in the cluster (`cert-manager/internal-ca`) | Inside step-ca, outside the cluster |
| What the cluster holds | The CA key | A provisioner password |
| Extra moving parts | None | The step-issuer controller, plus a **second** step-ca (one step-ca = one intermediate, and ours is the Edge CA) |
| Policy at issuance | None, by itself (see "Ready=True" below) | step-ca's policy engine (allowed names) |
| Revocation | None: short lifetimes | step-ca passive revocation |

**The production recommendation is to keep the CA key outside the cluster:** step-issuer, Vault, or a cloud CA.
The lab uses the CA issuer because it keeps the "Internal intermediate" in one visible place, and because it makes the risk easy to see:

> **The Secret is the CA.** `kubectl auth can-i get secret/internal-ca -n cert-manager` is the list of identities that can mint
> certificates for `*.pki.lab` and `*.cluster.local`. The script checks it: cert-manager yes, trust-manager no, workloads no.

## The CA Secret and what ends up in every issued Secret

```
Secret cert-manager/internal-ca          Secret istio-system/gw-pki-lab-tls (issued)
  tls.crt = Internal CA G1      ──────►    tls.crt = leaf + Internal CA G1   (a server can send the full chain)
  tls.key = Internal CA key                tls.key = the leaf key (ECDSA P-256)
  ca.crt  = Root CA R1          ──────►    ca.crt  = Root CA R1
```

## Findings worth a slide

1. **Defaults are policy.** A Certificate with only `dnsNames` gets RSA 2048, 90 days and **no extendedKeyUsage at all**:
   the cert is valid as server *and* client. Always set `privateKey`, `usages` and `duration`.
2. **`Ready=True` does not mean "valid".** cert-manager issued `www.google.com` from our Internal CA and reported success.
   The cert is useless: OpenSSL says `permitted subtree violation`, Go says `not authorized to sign for this name`.
   The name constraints from the ceremony protect *everyone else*. To refuse the request itself, add
   **cert-manager approver-policy**: a `CertificateRequestPolicy` that only allows `*.pki.lab` / `*.cluster.local` for this issuer.
   A deeper point: **a CA signs anything; only verifiers enforce constraints.** We saw the same with kubeadm in [doc 02](02-kubernetes-pki.md).
3. **trust-manager's trust namespace can read Secrets.** The chart gives trust-manager read access to Secrets in its trust namespace,
   because they can be Bundle sources. The default trust namespace is `cert-manager`, which holds the **CA key**.
   We moved it to `pki-trust`, and the check `can-i get secret/internal-ca` as trust-manager now says `no`.
4. **Renewal is a new key every time** (`rotationPolicy: Always`, the default since cert-manager 1.18). The demo uses
   `duration: 1h, renewBefore: 59m` and sees revision 1 → 2 with a new serial and a **new key** about a minute later.
   1 hour is cert-manager's minimum `duration`.
5. **Trust is opt-in per namespace.** Labelling a namespace makes `pki-lab-roots` appear within seconds; removing the label removes it.
   A pod with the bundle mounted reaches the Phase 3 LB (`https://app.pki.lab`). Without it, the image's public CA store
   says `unable to get local issuer certificate`.
6. **Only the root goes in a trust bundle.** Servers send their own intermediates, as HAProxy and this gateway cert do.
   Root rotation (phase 7) then means: add the new root as a **second source** of the Bundle. Every namespace gets both roots,
   and later the old one is removed.
7. **trust-manager normalises PEM.** It drops the final newline, so compare fingerprints, not bytes.

## Preview of phase 6: the gateway's client CA

For `tls.mode: MUTUAL`, Istio verifies client certificates against the `ca.crt` in the gateway's Secret. Here that is the
**root**. Since every intermediate chains to it, the gateway would accept client certs from the mesh CA, the Edge CA, or
anything else under our root. The demo proves it: a mesh-signed `spiffe://` client cert verifies against `root.crt`,
and is refused when the anchor is only the Internal CA.

Phase 6 therefore gives the gateway a **separate CA Secret** (`gw-pki-lab-tls-cacert`) that holds only the Internal CA.
This is the same "narrowest anchor" rule as the apiserver's `--client-ca-file` in doc 02.

## Try it yourself

```bash
export KUBECONFIG=$PWD/.kube/config
kubectl get clusterissuer,bundle
kubectl -n istio-system get certificate,certificaterequest
kubectl -n istio-system get secret gw-pki-lab-tls -o jsonpath='{.data.tls\.crt}' | base64 -d | openssl x509 -noout -text
kubectl auth can-i get secret/internal-ca -n cert-manager --as=system:serviceaccount:cert-manager:trust-manager
kubectl get configmap -A | grep pki-lab-roots
```
