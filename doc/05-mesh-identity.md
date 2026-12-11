# 05: Istio mesh identity with our Mesh CA

Run it:
- `make istio` sets up phase 5A, the plug-in CA. It also rolls back from 5B, so you can repeat the migration.
- `make istio-csr` sets up phase 5B: the migration to istio-csr, with a traffic loop running during the switch.
- `make demo-mesh` runs the guided demo. It works in both modes.

Scripts: [scripts/istio.sh](../scripts/istio.sh) and [scripts/demo-mesh.sh](../scripts/demo-mesh.sh).
Manifests: [k8s/istio/](../k8s/istio/) and [k8s/apps/apps.yaml](../k8s/apps/apps.yaml).

## What is installed

| Component | Version | Namespace | Job |
| --- | --- | --- | --- |
| istio base, istiod, gateway | 1.32.1 (Helm) | `istio-system` | Control plane; ingress gateway on NodePort 30443 → host `BRIDGE_IP:443` |
| PeerAuthentication `default` | STRICT | `istio-system` (mesh-wide) | A sidecar accepts only mTLS from a mesh identity |
| Gateway `pki-gw` + VirtualService `web` | – | `istio-system`, `app` | `https://gw.pki.lab` (Internal CA cert from phase 4) → `web.app:8080` |
| `app` namespace | – | sidecars injected | `web` (go-httpbin) and `client` (curl) |
| `legacy` namespace | – | **no** sidecars | `curl` and `openssl`: the "outside the mesh" view |
| istio-csr (5B only) | v0.20.0 | `istio-system` | gRPC CA for the sidecars; sends each CSR to cert-manager |
| ClusterIssuer `mesh-ca` (5B only) | type CA | – | Signs with **PKI Lab Mesh CA G1** (Secret `cert-manager/mesh-ca`) |

The trust domain is `pki.lab`, so an identity looks like `spiffe://pki.lab/ns/app/sa/web`.
Istio 1.32 injects **native sidecars** here without any setting (the script checks it): `istio-proxy` is an init container with `restartPolicy: Always`.
It starts before the app and stops after it.

## The two ways to put our CA into Istio

| | **5A: plug-in CA** (`cacerts`) | **5B: istio-csr** |
| --- | --- | --- |
| Who signs workload certs | istiod | cert-manager (ClusterIssuer `mesh-ca`), called by istio-csr |
| Where the Mesh CA key lives | Secret `istio-system/cacerts`, read by istiod | Secret `cert-manager/mesh-ca`. istiod has no CA key. |
| istiod's own serving cert | Signed by istiod itself | A cert-manager Certificate (`istiod-tls`) |
| istiod settings | `meshConfig.trustDomain` | plus `ENABLE_CA_SERVER=false`, `global.caAddress=cert-manager-istio-csr.istio-system.svc:443` |
| Workload cert lifetime | **24 h** (istiod default) | **1 h** (istio-csr default) |
| Workload cert details | Empty subject, SAN **critical** | Subject `O=` (empty organisation), SAN not critical |
| Audit trail | istiod logs | A CertificateRequest per CSR (istio-csr deletes it after signing) |
| Swap to an HSM, Vault or step-ca | Not possible: istiod needs the key as a file | Change the issuer, for example step-issuer or Vault |

In both modes the workload key is **RSA 2048**, the sidecar's default, although all our CAs use EC.
The chain is leaf → Mesh CA G1 → Root R1. Envoy sends 3 certs, so the root is sent too.

### `cacerts`: what goes in, and the double-root trap

```
ca-cert.pem    = mesh.crt       (the signing intermediate)
ca-key.pem     = mesh.key
root-cert.pem  = root.crt       (becomes Envoy's ROOTCA and ConfigMap istio-ca-root-cert)
cert-chain.pem = mesh.crt       (intermediate ONLY)
```

Istio 1.32 appends `root-cert.pem` to the chain itself. With the root also in `cert-chain.pem`, Envoy sent **4 certs: the root twice**.
istiod watches the `cacerts` files. After an update it logs `Update Istiod cacerts` and `Istiod certificates are reloaded`, with no restart.
The workloads keep their old certs until they renew.

### Why istio-csr runs in `istio-system`

istio-csr's own gRPC serving cert is signed by the Mesh CA. The ceremony limited the Mesh CA to `DNS:istio-system.svc` (and URI `pki.lab`).
A serving cert for `cert-manager-istio-csr.cert-manager.svc` is therefore **invalid**. The name constraints decided where the component may live.
istio-csr also needs the root as a file (`rootCAFile`) and does not trust the issuer's `ca.crt`. It comes from Secret `istio-system/istio-root-ca`.

## The migration: 5A → 5B with traffic running

`make istio-csr` runs a request loop from `app/client` to `web` every 0.5 s while it:

1. creates `cert-manager/mesh-ca`, ClusterIssuer `mesh-ca` and `istio-system/istio-root-ca`, then installs istio-csr;
2. upgrades istiod with `ENABLE_CA_SERVER=false` and `caAddress` set to istio-csr;
3. deletes `cacerts`, then waits 10 s;
4. restarts the gateway and waits for the rollout;
5. restarts web and waits.

This works because **the root does not change**. Old certs from istiod and new certs from cert-manager share the same anchor,
so old and new pods trust each other during the switch.

| Run | Requests | Failed |
| --- | --- | --- |
| First script: gateway and web restarted at the same time, no pause | 67 | **3** |
| Manual, step by step | 76 | 0 |
| Script, steps one after the other (as above), run 1 | 90 | 0 |
| Script, run 2 | 86 | 0 |

The cause of the 3 early failures was not proven. They went away when the restarts became sequential and each one waited for its rollout.
The lesson for production is the same either way: **change one thing at a time, and watch traffic while you do it.**
The script prints the time of every failed request, so a regression would be visible.
Rolling back (`make istio`) is the same in reverse: uninstall istio-csr, recreate `cacerts`, restart istiod and the workloads.

## Findings worth a slide

1. **The identity is the ServiceAccount.** The cert has no DNS name and no useful subject, only
   `URI:spiffe://pki.lab/ns/app/sa/web`. The CA checked the pod's ServiceAccount token before signing.
2. **STRICT, seen from outside:** plain HTTP gets `Connection reset by peer`. An `openssl s_client` gets further:
   it sees the SPIFFE cert and `Acceptable client certificate CA names: PKI Lab Root CA R1`.
   It then fails with TLS 1.3 alert 116, `certificate required`. The key exchange is `X25519MLKEM768`, a post-quantum hybrid.
3. **XFCC carries the verified caller.** `web` sees `URI=spiffe://pki.lab/ns/app/sa/client` for mesh calls, and the
   **gateway's** identity for calls from the laptop. TLS ends at the gateway, so the laptop's identity is lost there (phase 6).
4. **The Internal CA can mint a mesh identity.** Envoy's anchor is **Root R1**. The Internal CA is also under R1, and its
   name constraints only list DNS names. With no URI subtree, URIs are not constrained at all. A cert-manager Certificate from
   ClusterIssuer `internal-ca` with `uris: [spiffe://pki.lab/ns/app/sa/client]` gave a pod **outside the mesh** HTTP 200
   through STRICT, and `web` saw it as `app/client`. The same is true for the Edge and Kubernetes CAs.
   Fixes (the first one is applied and measured in phase 7, [doc 07](07-lifecycle-and-failures.md#fixing-the-phase-5-finding-a-narrow-mesh-anchor)):
   - give Istio the **Mesh CA as its only anchor** (`root-cert.pem = mesh.crt`). This is the narrowest-anchor rule from doc 01.
     The cost: rotating the Mesh CA becomes a trust-anchor rotation;
   - or add `excluded URI:pki.lab` (the URI host) to the name constraints of the other three intermediates.
     This needs a ceremony re-sign;
   - and limit who may request from `internal-ca` (approver-policy, see doc 04).
5. **istiod can read every Secret in the cluster.** The istiod chart grants `get/watch/list` on Secrets cluster-wide,
   with no option to turn it off ("needed for multicluster secret reading" and gateway credentials).
   So after the migration, istiod no longer *uses* a CA key, but it can still *read* `cert-manager/mesh-ca`.
   The script reports this as a finding. The real fix is to keep CA keys out of Kubernetes Secrets: step-issuer, Vault or a KMS.
6. **Shorter certs come for free with istio-csr.** The lifetime is 1 h instead of 24 h, renewed by the sidecar agent with no restart.
   This matters because the mesh has no revocation.
7. **The three anchors agree:** Envoy's `ROOTCA`, ConfigMap `istio-ca-root-cert` (Istio's own copy in every namespace) and
   `pki-lab-roots` (trust-manager) all have the fingerprint of R1. That is a good check after any rotation.
8. **`openssl s_client -cert` sends only the first certificate.** Without `-cert_chain`, the intermediate is missing and Envoy answers
   `unknown ca`. This is the missing-intermediate problem from doc 01 again, this time on the client side.

## Gotchas met while building this phase

| Symptom | Cause | Fix |
| --- | --- | --- |
| `s_client` sometimes shows no `certificate required` alert (1 run in many) | TLS 1.3 sends the alert after the handshake; `s_client` quits when its stdin ends, sometimes before the alert arrives | `-ign_eof` (or `-quiet`): wait until the server closes |
| `helm repo add https://istio-release.storage.googleapis.com/charts` → 403 | The old GCS repo is closed | `--repo https://blob.istio.io/istio-release/charts` |
| Envoy sends 4 certs, root twice | Root in both `cert-chain.pem` and `root-cert.pem` | `cert-chain.pem` = intermediate only |
| Sidecar check finds no `istio-proxy` container | Native sidecars: it is an init container | Look in `initContainers` with `restartPolicy: Always` |
| A log check fails although the line is in the log | `set -o pipefail` + `grep -q`: grep exits early, `kubectl logs` gets SIGPIPE (exit 141) | `grep ... >/dev/null` instead of `grep -q` on long input |
| `can-i get secret/mesh-ca` as istiod says `yes` | istiod's cluster-wide Secret RBAC | Report it (finding 5); keep keys outside Secrets |
| STRICT check times out (exit 28) right after a restart | Service endpoints still updating | Retry until the reset is seen |
| istio-csr cert invalid in namespace `cert-manager` | Mesh CA name constraints | Install it in `istio-system` |

## Try it yourself

```bash
export KUBECONFIG=$PWD/.kube/config PATH=$PWD/bin:$PATH
istioctl proxy-config secret deploy/web -n app
kubectl -n app exec deploy/client -- curl -s http://web.app:8080/headers      # XFCC
kubectl -n legacy exec deploy/curl -- curl -sS http://web.app:8080/get         # reset by STRICT
kubectl -n legacy exec deploy/openssl -- openssl s_client -connect web.app:8080 </dev/null
kubectl auth can-i get secret/mesh-ca -n cert-manager --as=system:serviceaccount:istio-system:istiod
kubectl -n istio-system logs deploy/istiod | grep -E 'cacerts|istiod/tls'
```
