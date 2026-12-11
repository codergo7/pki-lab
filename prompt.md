# Project: Building a PKI for Kubernetes + Istio + an external load balancer (lab + talk)

## Goal
I want to learn, and then present, how to design and run a PKI for a realistic platform:
- a Kubernetes cluster (kind),
- Istio, with workloads both inside the mesh and outside it,
- an external load balancer on a separate VM whose certificate is managed with ACME.

The result should be:
1. a reproducible hands-on lab,
2. a set of demo scripts that prove each trust relationship, with PASS/FAIL checks,
3. docs per topic,
4. a Slidev presentation with animated slides.

I learn by doing, so explain *why* at each step, not only *how*.

## Background: my previous project (read for conventions, do not modify)
`/home/gokhan/Documents/Security/Keycloak/Keycloak_POC` is a Keycloak + Istio + kind POC with:
- a Makefile with `make help`,
- one script per demo with numbered steps, PASS/FAIL checks and "Why:" lines,
- docs per topic in `doc/`,
- a Slidev deck in `presentation/slidev` with animated Vue components and a backup section with an index.

Reuse its conventions and style. Do NOT change anything in it, and do NOT touch its kind cluster `iam-poc` or any other existing cluster.

## Target architecture
- **External VM** running the load balancer, preferably HAProxy. Check which VM tool is installed: multipass, libvirt/virt-install, lima, or vagrant. Use what is there; ask before installing anything. Fallback: a Docker container on the kind network, clearly labelled as a "VM stand-in", with the trade-offs explained.
- **ACME:**
  - step-ca (Smallstep) as the lab's online CA, with an ACME provisioner.
  - The LB gets and renews its certificate with an ACME client: lego, acme.sh or certbot. Pick one and justify it.
  - Also explain what changes for Let's Encrypt: a public domain, DNS-01, rate limits, and the staging environment.
- **DNS:**
  - Lab domain `pki.lab`; ask me if you want a different one.
  - Run a small CoreDNS or dnsmasq so ACME validation and clients resolve names.
  - Don't edit `/etc/hosts` or system DNS without asking.
- **kind cluster** named `pki-lab`, with its own kubeconfig file inside the project. Give the Istio ingress gateway a reachable IP from the VM, using cloud-provider-kind, MetalLB or extraPortMappings. Explain the choice.
- **cert-manager + trust-manager:**
  - Issuers for internal certificates; Bundles to distribute trust.
  - Either a CA issuer, or step-issuer pointing at step-ca. Compare the two and pick one.
- **Istio**, phased:
  - Phase A: plug-in CA (the `cacerts` secret holding the mesh intermediate).
  - Phase B: cert-manager istio-csr, so istiod no longer holds a CA key. Compare the two.
- **Workloads:**
  - at least one app in the mesh (STRICT mTLS),
  - one pod outside the mesh (a namespace without injection),
  - one "external" service on the VM or another container.

## PKI design the lab must demonstrate
A hierarchy with one offline root and purpose-specific intermediates. Produce a table with these columns:
- CA,
- what it issues,
- lifetime,
- where the private key lives,
- who can use the key,
- how it is rotated,
- name constraints and path length.

| CA | Role |
| --- | --- |
| Root CA | Offline: key in `./pki/root`, encrypted, gitignored. Only signs intermediates. Run a scripted "ceremony". |
| Edge intermediate | Inside step-ca; issues the LB certs through ACME. Use short lifetimes so renewal is visible in the demo. |
| Kubernetes intermediate | The cluster CA. Try to make kind/kubeadm use a CA signed by our root by pre-placing `ca.crt`/`ca.key` with extraMounts into `/etc/kubernetes/pki`. If that isn't feasible, explain why and show kind's own self-signed CAs instead. Also explain the separate etcd and front-proxy CAs, the kubelet serving and client certs, and kubeconfig client certs. |
| Mesh intermediate | Istio workload certs: SPIFFE IDs, 24h default lifetime, automatic rotation. |
| Internal intermediate | cert-manager: the ingress gateway server cert, the LB→gateway client cert, and out-of-mesh workload certs. |

Also cover:
- trust distribution: the client, the VM trust store, trust-manager Bundles, and Istio's mesh trust;
- SAN vs CN, EKU (serverAuth vs clientAuth);
- chain building and the missing-intermediate problem;
- revocation trade-offs: CRL/OCSP vs short-lived certs.

## Traffic flows to prove (each is a demo check)
1. **Client → LB:** the chain is edge intermediate → root; correct SANs; `curl --cacert root.crt` works; without the root it fails.
2. **LB → ingress gateway:**
   - Re-encrypt. HAProxy verifies the gateway cert against the internal CA and presents a client cert. The Gateway uses `tls.mode: MUTUAL`.
   - Also show TLS passthrough (SNI routing) as an alternative, with trade-offs.
3. **Gateway → mesh apps:**
   - STRICT mTLS; inspect with `istioctl proxy-config secret`.
   - Decode the workload cert, show its SPIFFE ID, and prove the chain ends at OUR root.
4. **Out-of-mesh pod → mesh app:**
   - It fails under STRICT, with the exact error shown.
   - Then the right fix: go through the gateway with a cert-manager client cert.
   - Also the risky fix, PERMISSIVE for a port, explained as risky.
5. **Mesh app → external service:** TLS origination with a DestinationRule (`caCertificates` or `credentialName`) against a service whose cert comes from our internal CA.
6. **Stretch:** the VM as a mesh member (WorkloadEntry). Only if time allows; explain the complexity.

## Lifecycle and failure demos
- **Lifecycle:**
  - issue;
  - automatic renewal: ACME client on the VM, cert-manager `renewBefore`, Istio workload rotation;
  - revoke with step-ca;
  - rotate the mesh intermediate without downtime;
  - stretch: rotate the root with an overlapping trust bundle.
- **Failure gallery.** For each case, show the exact error from curl, openssl or the Envoy logs, and what it means:
  - expired cert,
  - wrong SAN,
  - missing intermediate,
  - untrusted root,
  - wrong EKU,
  - clock skew,
  - client cert missing on MUTUAL.

## Tools and versions
- Linux (Ubuntu) laptop with Docker and kind.
- At the start, check the current stable versions of kind, Istio, cert-manager, trust-manager, istio-csr, step-ca/step CLI and HAProxy, and pin them as Makefile variables.
- Check the official docs rather than relying on memory, and note any version-specific behaviour.
- Inspection tools: openssl, step, istioctl, kubectl.

## Conventions (must follow)
- **Makefile:**
  - `make help`, `up`, `down`, `clean`;
  - one target per lab phase and per demo (`demo-*`).
- **Scripts in `scripts/`:**
  - idempotent;
  - numbered steps, each with a short "Why:" line;
  - PASS/FAIL checks with a total at the end, and a non-zero exit on failure;
  - cleanup traps.
- **Docs and README:** one markdown file per topic in `doc/`. The README has a learning path and links.
- **Private keys never in version control:** put them in `.gitignore` and tell me where they are.
- **Never run any git command,** not even `git status`. I commit myself.
- **Ask before applying review or wording changes,** unless I say "do it" or "apply".
- **Verify end-to-end on the cluster** before saying something works. Report failures honestly, with the output.
- **Only touch the `pki-lab` cluster** and the containers or VMs you created for this project.

## Presentation
- Slidev in `presentation/slidev`, like my previous project:
  - one concept per slide, with an animated Vue component (`clicks`);
  - slide numbers;
  - a backup section with an index slide.
- Speaker notes in natural spoken English for a European audience: clear, short sentences, no idioms.
- Every live demo gets a matching animated slide that replays it, in case the live demo fails.
- Check the slides with Playwright screenshots for overflow and overlap.
- Proposed story arc (improve it if you see a better one):
  1. Why PKI matters here
  2. Basics: keys, certs, chains, trust stores, SAN, EKU
  3. Designing the hierarchy
  4. The edge and ACME
  5. Kubernetes' own PKI
  6. Mesh identity: SPIFFE and Istio CA
  7. Outside the mesh
  8. Lifecycle and rotation
  9. Failure gallery
  10. Lessons and takeaways
- Ask me the talk length before designing the slides.

## Working plan (stop after each phase, summarise, wait for my go)
0. **Plan:**
   - Propose the architecture diagram, the CA table, tool choices with reasons, and pinned versions.
   - List open questions: VM tool, domain, talk length.
   - No code yet.
1. **Root + intermediates ceremony.** Done when `openssl verify` passes for every chain and the name constraints are shown.
2. **kind cluster** (custom CA if feasible) **plus a Kubernetes PKI exploration lab.**
3. **DNS + step-ca + VM + HAProxy + ACME.** Done when `curl --cacert root.crt https://app.pki.lab` works and a renewal has been observed.
4. **cert-manager + trust-manager + issuers;** the gateway certificate.
5. **Istio with plug-in CA,** STRICT mTLS checks; then migrate to istio-csr.
6. **LB → gateway mTLS;** the out-of-mesh and external flows.
7. **Lifecycle and failure demos.**
8. **Docs and slides.**

Start with Phase 0 only.