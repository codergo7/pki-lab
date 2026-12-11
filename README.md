# PKI lab: Kubernetes + Istio + an external load balancer

A hands-on lab, plus demo scripts and a talk, that shows how to design and run a PKI for a realistic platform:
- a kind cluster,
- Istio with workloads in and out of the mesh,
- an HAProxy load balancer on a separate VM, with its certificate managed through ACME.

Every demo script has numbered steps, a "Why:" line per step and PASS/FAIL checks.

```bash
make help        # all targets
make up          # build the whole lab, every step checked (about 10 minutes once images are cached)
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
| 6 | Crossing boundaries: LB → gateway mTLS (MUTUAL) and passthrough, out-of-mesh pod, mesh → external (TLS origination) | [doc/06-crossing-boundaries.md](doc/06-crossing-boundaries.md) | `make flows`, `make demo-flows` | done |
| 7 | Lifecycle (renewal, revocation + CRL, narrow mesh anchor, Mesh CA rotation with overlap) and the failure gallery | [doc/07-lifecycle-and-failures.md](doc/07-lifecycle-and-failures.md) | `make demo-lifecycle`, `make demo-failures` | done |
| 8 | The talk: animated Slidev deck, one replay slide per live demo, speaker notes | [presentation/slidev/README.md](presentation/slidev/README.md) | `make slides`, `make slides-check` | done |

## Where the secrets are

Private keys: `pki/<ca>/<ca>.key` (also `pki/mesh-g2/mesh-g2.key`, made by `make demo-lifecycle`). Passphrases: `secrets/`. The lab kubeconfig: `.kube/config`.
All are in [.gitignore](.gitignore). Details: [doc/01-hierarchy-and-ceremony.md](doc/01-hierarchy-and-ceremony.md#where-the-keys-are).

## Pinned versions

`make versions`. The reasons are in [doc/00-plan.md](doc/00-plan.md#5-pinned-versions-makefile-variables).

## A full run, end to end

`make down && make up`, then every demo (11 Dec 2026, 890 s for all of it):

| Step | Checks |
| --- | --- |
| `make up`: ceremony / edge / cluster / cert-manager / Istio 5A / Istio 5B / flows | 57 / 14 / 12 / 17 / 15 / 17 / 21, all passed |
| `make demo-k8s-pki` · `demo-edge` · `demo-certmanager` | 24 · 16 · 16, all passed |
| `make demo-flows` · `demo-failures` | 19 · 16, all passed |
| `make demo-mesh` | 12/13: `openssl s_client` closed before the TLS alert arrived (a race). Fixed with `-ign_eof`; 13/13 since (also at the end of the same run) |
| `make demo-lifecycle` | 28/29: 1 of 122 requests lost while a pod restarted (HTTP 503; a re-run with more logging showed Envoy's "remote connection failure"). Fixed with a `preStop` sleep in the apps and connection retries in HAProxy; 28/28 since, 0 failed requests in all 6 rotation rounds |

The lost request was not a PKI problem: the gateway still routed to a pod that had already stopped. Doc 07 has the details.
