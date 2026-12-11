# PKI lab: Kubernetes + Istio + an external load balancer

A hands-on lab, plus demo scripts and a talk, that shows how to design and run a PKI for a realistic platform:
- a kind cluster,
- Istio with workloads in and out of the mesh,
- an HAProxy load balancer on a separate VM, with its certificate managed through ACME.

Every demo script has numbered steps, a "Why:" line per step and PASS/FAIL checks.

```bash
make help        # all targets
make up          # build what exists so far (about 2 minutes once images are cached)
make down        # stop: cluster deleted, VM and containers stopped, PKI kept
```

## Learning path

| # | Topic | Doc | Run | Status |
| --- | --- | --- | --- | --- |
| 0 | Plan: architecture, CA table, tool choices, versions | [doc/00-plan.md](doc/00-plan.md) | – | done |
| 1 | Root + intermediates ceremony, name constraints, EKU, pathlen | [doc/01-hierarchy-and-ceremony.md](doc/01-hierarchy-and-ceremony.md) | `make ceremony` | done |
| 2 | kind with our Kubernetes CA; Kubernetes' own PKI (4 trust domains, CSR API, no revocation) | [doc/02-kubernetes-pki.md](doc/02-kubernetes-pki.md) | `make cluster`, `make demo-k8s-pki` | done |
| 3 | The edge: DNS + step-ca + LB VM (HAProxy) + ACME (lego), live renewal; Let's Encrypt differences | [doc/03-edge-and-acme.md](doc/03-edge-and-acme.md) | `make edge`, `make demo-edge` | done |
| 4 | cert-manager + trust-manager: Internal CA issuer, Bundles, gateway certificate, defaults and pitfalls | [doc/04-cert-manager-and-trust.md](doc/04-cert-manager-and-trust.md) | `make certmanager`, `make demo-certmanager` | done |
| 5 | Istio: plug-in CA, STRICT mTLS, SPIFFE identities, migration to istio-csr with traffic running | [doc/05-mesh-identity.md](doc/05-mesh-identity.md) | `make istio`, `make istio-csr`, `make demo-mesh` | done |
| 6 | LB → gateway mTLS; out-of-mesh and external flows | – | – | next |
| 7 | Lifecycle and failure gallery | – | – | |
| 8 | Slides | – | – | |

## Where the secrets are

Private keys: `pki/<ca>/<ca>.key`. Passphrases: `secrets/`. The lab kubeconfig: `.kube/config`.
All are in [.gitignore](.gitignore). Details: [doc/01-hierarchy-and-ceremony.md](doc/01-hierarchy-and-ceremony.md#where-the-keys-are).

## Pinned versions

`make versions`. The reasons are in [doc/00-plan.md](doc/00-plan.md#5-pinned-versions-makefile-variables).
