# Phase 0: plan

Status: approved 2026-12-11 (multipass, `pki.lab`, `curl --resolve`, binaries in `./bin`; talk length still open).
Checked on 2026-12-11 against GitHub releases and the official docs (links at the end).

---

## 1. What I found on this laptop

| Item | Found | Consequence |
| --- | --- | --- |
| VM tools: multipass, virt-install/virsh, lima, vagrant | **none installed** | Need your decision (open question Q1) |
| `/dev/kvm` | present, snap present | multipass (snap) would work with hardware virtualisation |
| docker, kind v0.33.0, kubectl v1.37.2, helm v4.3.0 | installed | OK |
| istioctl | 1.32.0 in `~/.istioctl` | I will **not** use or change it; the lab pins its own copy in `./bin` |
| step, step-ca, lego, haproxy | missing | Download pinned binaries into `./bin` (Q5) |
| certbot 4.0.0 | installed | Not used (see ACME client choice) |
| openssl 3.5.5, node 22 | installed | OK |
| Existing kind clusters | `cka` only (`iam-poc` does not exist right now) | Never touched. Every command uses `--name pki-lab` and `KUBECONFIG=./.kube/config` |
| Host | Ubuntu 26.04, 20 CPUs, 30 GB RAM (12 GB available) | Enough for 1 control plane + 1 worker + a 2 GB VM |

---

## 2. Architecture

```
                              laptop (client: curl --cacert pki/root/root.crt)
                                   │  app.pki.lab:443 / pt.pki.lab:443
                                   ▼
 ┌──────────────── VM "pki-lb" (multipass, Ubuntu) ────────────────┐
 │ HAProxy 3.4 LTS                                                  │
 │   :80   ACME http-01 (served by lego) + redirect                 │
 │   :443  SNI router ─┬─ app.pki.lab → TLS terminate (edge cert)   │
 │                     │     → re-encrypt + client cert ────────┐   │
 │                     └─ pt.pki.lab  → TCP passthrough ────────┤   │
 │ lego (ACME client) + systemd timer → hitless cert update     │   │
 │ ext-api :8443 (nginx, cert from Internal CA)  ◄── flow 5     │   │
 └──────────────────────────────────────────────────────────────┼───┘
            ▲ ACME (https://ca.pki.lab:9000)                     │
            │ DNS (pki.lab)                                      │ host bridge IP:443
 ┌──────── laptop docker ─────────────┐                          ▼
 │ pki-dns   CoreDNS  zone pki.lab    │   ┌──────── kind cluster "pki-lab" (k8s 1.36.4) ─────────┐
 │ pki-ca    step-ca  (Edge int.)     │   │ extraPortMappings host:443 → NodePort 30443          │
 └────────────────────────────────────┘   │ istio-ingressgateway  gw.pki.lab  tls.mode MUTUAL    │
                                          │         │ STRICT mTLS (SPIFFE spiffe://pki.lab/...)   │
   offline:  pki/root  (encrypted key,    │         ▼                                            │
             only used in "ceremony")     │ ns app   (injected)   httpbin-like apps              │
                                          │ ns legacy (no inject) curl pod  ◄── flow 4           │
                                          │ cert-manager + trust-manager + (phase B) istio-csr   │
                                          │ apiserver/kubelet certs from Kubernetes int.         │
                                          └──────────────────────────────────────────────────────┘
```

Names (all in the zone `pki.lab`, served by `pki-dns`):

| Name | Points to | Purpose |
| --- | --- | --- |
| `app.pki.lab` | VM | Public entry, re-encrypt path |
| `pt.pki.lab` | VM | Public entry, passthrough path |
| `ca.pki.lab` | host bridge IP (step-ca published port) | ACME directory |
| `gw.pki.lab` | host bridge IP (kind port mapping) | Istio ingress gateway, as the LB sees it |
| `ext.pki.lab` | VM | "External" service for flow 5 |

### Why this network layout (the important part)

> **Update (phase 2):** the cluster no longer uses the shared Docker network `kind`. It runs on its own network
> `pki-lab` with the fixed subnet `172.30.0.0/24`, so the Kubernetes CA's name constraints match the node IPs.
> See doc/02. `pki-dns` (172.30.0.53) and `pki-ca` (172.30.0.9) are on this network too.
>
> **Update (phase 3):** VM image is Ubuntu **26.04** (the HAProxy 3.4 PPA builds only for it). multipass 1.17
> uses zone bridges (`mpqemubrzone1`, 10.97.0.1). Lab DNS listens on the bridge at **:1053** (53 = multipass dnsmasq,
> 5353 = mDNS). Edge leaf lifetime is **10 min** (`EDGE_CERT_DURATION`). See doc/03.

A real VM lives on its own bridge (multipass: `mpqemubr0`, 10.x). The kind nodes live on the
Docker network `kind` (172.18.x). **Docker's iptables rules drop traffic that is forwarded from
another bridge into a Docker bridge.** So the VM cannot reach a 172.18.x address unless I add a rule to
`DOCKER-USER` on your host. That is a system change, and I want to avoid it.

That decides the gateway exposure:

| Option | How the VM reaches the gateway | Verdict |
| --- | --- | --- |
| **extraPortMappings** (chosen) | host bridge IP:443 → kind node:30443 → gateway NodePort | Works from the VM without any host firewall change. Deterministic. Bound to the bridge IP only, not to `0.0.0.0`, so it is not exposed on your LAN. |
| cloud-provider-kind | LoadBalancer IP on the `kind` Docker network | Needs a host process, plus a route and a `DOCKER-USER` rule for the VM. Best choice if we use the Docker stand-in instead of a VM. |
| MetalLB | L2 IP from the `kind` subnet | Same reachability problem as cloud-provider-kind, plus one more component to explain. |

The same logic applies to `pki-dns` and `pki-ca`. They publish their ports on the host bridge IP.
step-ca reaches the VM on port 80 for http-01 through normal outbound NAT, which Docker allows.

If you choose the Docker stand-in (Q1), I switch to **cloud-provider-kind**: everything is on the
`kind` network, and the gateway gets a real LoadBalancer IP. The trade-offs of the stand-in: there is
no separate kernel or trust store, no real network boundary, and "the VM" shares the Docker daemon.
That is fine for TLS, but less honest as a story about an "external LB".

---

## 3. The CA hierarchy

Algorithms: root ECDSA P-384, intermediates and leaves ECDSA P-256 (RSA 2048 only where a tool needs it).
Trust domain for SPIFFE: `pki.lab` (not `cluster.local`), so the IDs are visibly ours.

| CA | What it issues | Lifetime (CA / leaves) | Where the private key lives | Who can use the key | How it is rotated | Name constraints / pathlen |
| --- | --- | --- | --- | --- | --- | --- |
| **Root CA** "PKI Lab Root" | Only intermediate CA certs | 10 y / – | `./pki/root/root.key`, AES-256 encrypted, gitignored. Passphrase typed during an interactive ceremony; with `make up` it is generated into `secrets/root.pass` (lab shortcut, see doc/01) | You, during the scripted ceremony (`make ceremony`) | New root, then an overlap period with a trust bundle holding old + new (stretch demo) | `pathlen:1`, no name constraints (they belong on the intermediates) |
| **Edge intermediate** | LB server certs via ACME | 1 y / **1 h** default (min 5 m, max 24 h), so renewal is visible | Inside the `pki-ca` container volume (`./pki/edge/`), encrypted; password file in `./secrets/` (gitignored) | step-ca process only | Ceremony signs a new intermediate; swap it in step-ca; clients trust the root, so no client change | `pathlen:0`; permitted DNS `pki.lab`, `.pki.lab`; no IP SANs; EKU serverAuth only via the step-ca template |
| **Kubernetes intermediate** | apiserver serving cert, kubelet client/serving certs, admin kubeconfig, CSR API | **2 y** (it must outlive the 1-y kubeadm leaves) / 1 y; kubelet client rotates automatically | `/etc/kubernetes/pki/ca.key` in the control-plane container (placed with extraMounts); copy in `./pki/kubernetes/` | kubeadm, kube-controller-manager (CSR signer) | Hard: kubeadm renews leaves, **not** CAs. Manual multi-step CA rotation (explained, not demoed) | `pathlen:0`. Name constraints: I will **try** DNS `.cluster.local`, `kubernetes*`, `localhost`, node names, plus IP 10.96.0.0/12, 172.16.0.0/12 and 127.0.0.0/8. If kubeadm or kubelet SANs break it, I'll report the exact error and drop them. That failure is itself a lesson. |
| **Mesh intermediate** | Istio workload certs (SPIFFE URI SAN, serverAuth + clientAuth) | 1 y / **24 h**, rotated by istio-agent at ~50 % lifetime | Phase A: Secret `istio-system/cacerts` (used by istiod). Phase B: Secret in `cert-manager` namespace (used by cert-manager through istio-csr), and istiod holds no CA key | Phase A: istiod. Phase B: cert-manager controller only | New intermediate under the same root, swap, restart istiod / re-issue. Workloads trust the root, so it is zero-downtime | `pathlen:0`; URI constraint `spiffe://pki.lab`. **Needs verification:** is a URI name constraint enforced by Envoy/BoringSSL and by Go? I'll test it in Phase 1 + 5 and report |
| **Internal intermediate** | Gateway server cert (`gw.pki.lab`), LB→gateway client cert (clientAuth only), out-of-mesh workload certs, `ext.pki.lab` | 1 y / 24 h, `renewBefore` 8 h (demo: 1 h / 40 m; 1 h is cert-manager's minimum) | Secret `cert-manager/internal-ca` (CA issuer) | cert-manager controller (RBAC: nobody else reads that Secret) | Ceremony issues a new intermediate, update the Secret, cert-manager re-issues | `pathlen:0`; permitted DNS `pki.lab`, `.pki.lab`, `.svc.cluster.local`, `.cluster.local` |

Separate CAs that kubeadm keeps by design, and I'll show them **as kind/kubeadm generates them** (self-signed):
- **etcd CA:** etcd peer, server and client certs. It is a separate trust domain, so a cluster-CA cert cannot talk to etcd.
- **front-proxy CA:** the aggregation layer. It **must** differ from the cluster CA. Otherwise any client cert from the cluster CA could claim to be the aggregator and set `X-Remote-User`.
- **ServiceAccount signing key (`sa.key`):** this is not a CA, but it is a key that signs tokens. It is a good contrast.

Key lesson the table shows: **each consumer trusts the narrowest anchor it needs.** The apiserver trusts
the Kubernetes intermediate as its client CA, **not** the root. So a cert from the mesh intermediate, which also
chains to our root, can never log in to the apiserver. I'll prove that with a check.

---

## 4. Tool choices (with reasons)

### ACME client on the LB: **lego**
| | lego | acme.sh | certbot |
| --- | --- | --- | --- |
| Install | one static Go binary | shell script, many deps | Python + plugins |
| Custom CA root | `LEGO_CA_CERTIFICATES` env | `--ca-bundle` | `REQUESTS_CA_BUNDLE` |
| Short lifetimes | renewal based on lifetime/ARI (to verify in v5) | days granularity | `renew_before_expiry` (days by default) |
| HAProxy | hook script → runtime API `set ssl cert` | built-in HAProxy deploy hook | hook script |
| Teaching value | every step is explicit | hook hides the details | heavy |

I pick lego because it is explicit and small, and it is the same client people use for Let's Encrypt DNS-01 with 100+ DNS providers.
**To verify in Phase 3:** lego v5 is a new major version. I'll check its renew flags (`--dynamic` / ARI) against 1-hour certs. If they don't handle sub-day lifetimes, I'll use an explicit threshold on a 5-minute timer.
I'll also mention that HAProxy 3.2+ has an **experimental built-in ACME client**. It is good to know about, but I don't use it here because it hides the ACME client.

Cert reload: the hook writes the PEM and pushes it with the HAProxy runtime API (`set ssl cert` + `commit ssl cert`).
That is a hitless update with no reload. I'll also show the reload variant for contrast.

Challenge type: **http-01** (the LB owns port 80). DNS-01 and TLS-ALPN-01 are explained, not demoed.

### Internal issuer: **cert-manager CA issuer** (not step-issuer)
| | CA issuer | step-issuer → step-ca |
| --- | --- | --- |
| Where the intermediate key lives | Secret in the cluster | step-ca, outside the cluster |
| Cluster holds | the CA key | only a provisioner password |
| Moving parts | none extra | step-issuer controller + a 2nd step-ca (one step-ca = one intermediate, and the edge one is already used) |
| Revocation | none (short-lived) | step-ca passive revocation |

The key outside the cluster is the better production pattern, and I will say so in the docs and on a slide.
For the lab, the CA issuer keeps the "Internal intermediate" role in one clear place, and it makes the risk visible:
**a Secret with a CA key = whoever can read Secrets in `cert-manager` can mint certs.**
Optional stretch: a second step-ca + step-issuer, to show the alternative.

### Istio CA: Phase A plug-in CA → Phase B istio-csr
| | Plug-in CA (`cacerts`) | istio-csr |
| --- | --- | --- |
| Who signs workload certs | istiod | cert-manager (any issuer) |
| CA key in istiod | yes | **no** (`ENABLE_CA_SERVER=false`) |
| Root pinning | `root-cert.pem` in `cacerts` | `app.tls.rootCAFile` (the docs recommend pinning, against signer hijacking) |
| Install order | any | **istio-csr before istiod**; "installing istio-csr after Istio is not supported" |

Version note: for Istio 1.24 and newer, istio-csr v0.13 or later is required. We use v0.20.0.
Because of the install-order rule, Phase B is a **controlled reinstall of istiod**, not a hot switch.
Workloads keep working because both phases chain to the same root. I'll measure and show any gap.

### VM and load balancer
- VM: **multipass** (if you approve installing it, Q1). Ubuntu LTS image, 2 vCPU / 2 GB.
- HAProxy **3.4 LTS** (EOL 2031-Q2) from the official HAProxy PPA in the VM, and not the distro package, so the version is pinned.

### DNS: **CoreDNS** container `pki-dns`
- It serves the `pki.lab` zone from a file in the project.
- The VM uses it (netplan in the VM; that is the VM we own).
- The kind cluster's CoreDNS forwards `pki.lab` to it, so pods resolve `ext.pki.lab`.
- The laptop uses `curl --resolve` by default. I will **not** touch `/etc/hosts` or systemd-resolved (Q4).

---

## 5. Pinned versions (Makefile variables)

| Variable | Version | Note |
| --- | --- | --- |
| `KIND_VERSION` | v0.33.0 | already installed |
| `K8S_NODE_IMAGE` | `kindest/node:v1.36.4@sha256:099e0493…faed` | **Not** kind's default 1.37.0: cert-manager 1.21 supports Kubernetes 1.33 → 1.36 only. Istio 1.32 supports 1.33 → 1.37. 1.36 is the overlap |
| `ISTIO_VERSION` | 1.32.1 | current release; istioctl downloaded into `./bin` |
| `CERT_MANAGER_VERSION` | v1.21.3 | 1.22 is upcoming; I'll pin 1.21 unless it ships before Phase 4 |
| `TRUST_MANAGER_VERSION` | v0.26.0 | |
| `ISTIO_CSR_VERSION` | v0.20.0 | |
| `STEP_CA_VERSION` | v0.30.2 | |
| `STEP_CLI_VERSION` | v0.31.0 | |
| `STEP_ISSUER_VERSION` | v0.12.0 | only for the optional stretch |
| `HAPROXY_BRANCH` | 3.4 (3.4.9) | latest LTS; 3.5.0 is "stable" (shorter support) |
| `LEGO_VERSION` | v5.10.0 | released yesterday; if it is buggy I fall back to the last 5.9.x |
| `COREDNS_VERSION` | 1.15.0 | |
| `CLOUD_PROVIDER_KIND_VERSION` | v0.12.0 | only if Docker stand-in |
| Slidev / playwright-chromium | 52.20.1 / 1.63.0 | same as the Keycloak_POC deck (package-lock copied) |

---

## 6. Story arc for the talk (small changes to yours)

1. **Why PKI matters here.** Open with the failure: one expired cert = outage. Then show the map of all trust relationships.
2. **Basics:** keys, certs, chains, trust stores, SAN, EKU.
3. **Designing the hierarchy:** offline root, purpose-specific intermediates, name constraints. *Moved up: "narrowest trust anchor" as a first principle.*
4. **The edge and ACME:** step-ca, lego, HAProxy; what changes for Let's Encrypt.
5. **Kubernetes' own PKI:** four trust domains (cluster CA, etcd, front-proxy, SA key).
6. **Mesh identity:** SPIFFE, the Istio CA, plug-in CA → istio-csr.
7. **Crossing boundaries** *(was "Outside the mesh")*: LB→gateway mTLS, the out-of-mesh pod, external services. All the flows where two trust systems meet.
8. **Lifecycle and rotation:** renewal, revocation vs short-lived certs, intermediate rotation.
9. **Failure gallery:** each failure as an "error message → meaning" pair.
10. **Lessons and takeaways.**

Each demo gets its replay slide; backup section with an index, as in the Keycloak deck.

---

## 7. Planned layout (created from Phase 1 on)

```
Makefile               help, up, down, clean, ceremony, cluster, edge, certmanager, istio-a, istio-b, flows, demo-*
pki/                   root/, edge/, kubernetes/, mesh/, internal/   (*.key gitignored; certs kept)
secrets/               passwords (gitignored)
kind/pki-lab.yaml      cluster config (extraMounts for the Kubernetes intermediate, port mappings)
vm/                    cloud-init, haproxy.cfg, lego hook
dns/                   Corefile, zone file
step-ca/               ca.json template
k8s/                   cert-manager, trust-manager, istio, apps, gateways
scripts/               ceremony.sh, demo-*.sh (numbered steps, Why:, PASS/FAIL, traps)
doc/                   one file per topic
presentation/slidev/
bin/                   pinned tool binaries (gitignored)
.kube/config           kubeconfig for pki-lab only (gitignored)
```

---

## 8. Risks I already see

1. **The custom CA in kind** depends on kubeadm using an existing `ca.crt`/`ca.key`. kubeadm supports that officially ("external CA, key present"), but whether kind's flow keeps it needs a test. Fallback: kind's own CAs, with the explanation.
2. **URI name constraints** on the mesh intermediate: support in BoringSSL and Go needs testing.
3. **Name constraints on the Kubernetes intermediate** may reject the node IP SANs (172.18.x) or other SANs.
4. **lego v5** renew behaviour with 1-hour certs.
5. **istio-csr install order** means Phase B is a reinstall, not a live switch.
6. **Laptop sleep:** clock skew in the VM after suspend can break short-lived certs. That is useful for the clock-skew demo, but annoying otherwise. The VM will run chrony.

---

## 9. Open questions

- **Q1 VM tool:** no VM tool is installed. Options:
  - (a) install **multipass** with `sudo snap install multipass` (recommended: real VM, KVM present);
  - (b) install LXD (`lxc launch --vm`);
  - (c) no install: the Docker stand-in, with cloud-provider-kind.
- **Q2 Domain:** `pki.lab` OK?
- **Q3 Talk length:** 20, 30, 45 or 60 minutes? This sets the slide count and how many demos run live.
- **Q4 Laptop DNS:** keep `curl --resolve` (default, no system change)? Or may I add a per-interface systemd-resolved rule for `~pki.lab` only (reversible, `make dns-host` / `make dns-host-off`)?
- **Q5 Binaries:** OK to download pinned `step`, `step-ca`, `istioctl` and `lego` into `./bin`? Nothing goes to system paths; HAProxy goes inside the VM only.

## Sources
- kind v0.33.0 release (default image 1.37.0, 1.36.4 digest): https://github.com/kubernetes-sigs/kind/releases/tag/v0.33.0
- Istio supported releases: https://istio.io/latest/docs/releases/supported-releases/
- cert-manager supported releases: https://cert-manager.io/docs/releases/
- istio-csr installation: https://cert-manager.io/docs/usage/istio-csr/installation/
- step-ca provisioners / configuration: https://smallstep.com/docs/step-ca/provisioners/#acme , https://smallstep.com/docs/step-ca/configuration/
- HAProxy branches: https://www.haproxy.org/
- Release tags: GitHub releases API for each project (queried 2026-12-11)
