# The talk: "Who do you trust, and for what?"

An animated Slidev deck for the PKI lab: about **45 minutes**, 27 main slides plus 9 backup slides.
Every live demo has a **replay slide** right after it. The replay types out real output from the lab's scripts, click by
click, so the talk still works when a demo or the Wi-Fi does not.

```bash
make slides          # from the repo root: presenter mode on http://localhost:3030 (npm ci on first use)
make slides-build    # static site in presentation/slidev/dist
make slides-check    # Playwright: screenshot every slide at every click, report layout problems
```

`make slides-check` writes `build/slides-shots/sNN-cKK.png` (slide NN after KK clicks). It fails when content leaves the
slide canvas or the page logs an error. `LAST=1 make slides-check` checks only the final click of each slide (faster).

## Structure

| Part | Slides | Live demo |
| --- | --- | --- |
| Opening | cover · "one expired cert is an outage" · agenda | – |
| Foundations | trust map · how a chain is checked · the hierarchy → replay | `make ceremony` |
| Platform | Kubernetes' four PKIs → replay · ACME at the edge → replay · cert-manager → replay | `demo-k8s-pki`, `demo-edge`, `demo-certmanager` |
| Mesh and flows | workload identity · STRICT and the forged identity → replay · TLS sessions per path · the gateway's two locks → replay | `demo-mesh`, `demo-flows` |
| Operations | rotation · revocation → replay · failure gallery → replay | `demo-lifecycle`, `demo-failures` |
| Close | five findings · five rules · questions · backup index + 8 backup slides | – |

**Timing.** Measured with `AUTO=1` (no pauses): `make demo-mesh` 2 s, `make demo-failures` 3 s, `make demo-flows` 13 s,
`make demo-lifecycle` about 4 minutes (rolling restarts), `make demo-edge` about 5 minutes (316 s: it waits for a live renewal).
Without `AUTO=1` each step waits for Enter, so you set the pace. The short ones run well live. For `demo-lifecycle` and the
renewal wait in `demo-edge`, start them before the talk or show the replay. Prepare with `make up` and one run of each demo.

Speaker notes are under each slide (presenter mode shows them, with `[click]` marks). They use short sentences in plain
spoken English, for an international audience.

## Components

Each component reads the slide's click counter and animates one step per click. The slide's frontmatter must give
`clicks: N` with the number in the table.

| Component | clicks | What it shows |
| --- | --- | --- |
| `TrustMap` | 7 | the whole lab; one hop per click, coloured by the CA that secures it, packets on every hop |
| `ChainVerify` | 6 | leaf → intermediate → root, the six checks, who sends what, the missing intermediate |
| `Hierarchy` | 6 | Root R1 and the four intermediates: constraints, EKU, lifetimes, refused test leaves, narrowest anchor |
| `K8sDomains` | 6 | cluster / etcd / front-proxy CA and the SA key; the CA key is cluster-admin; no revocation |
| `AcmeFlow` | 7 | one ACME http-01 order as a sequence diagram, then the renewal rhythm |
| `CertManagerFlow` | 7 | Certificate → CertificateRequest → ClusterIssuer → Secret, renewal, Ready≠valid, trust-manager |
| `MeshIdentity` | 6 | the SPIFFE cert, CSR + token, the CA key moving from istiod to cert-manager, the finding |
| `StrictGate` | 5 | three callers at a STRICT sidecar; the forged identity, then the narrow anchor |
| `BoundaryFlows` | 5 | re-encrypt, XFCC, passthrough, out-of-mesh pod, egress: count the TLS sessions |
| `GatewayBouncer` | 6 | five callers at the MUTUAL gateway; deleting `-cacert` lets a Kubernetes CA cert in |
| `RotationDance` | 5 | prepare, overlap, switch, retire; pods move to G2; the failed-request counter |
| `RevocationCRL` | 5 | revoke, curl does not care, `--crlfile` does, short lives, the CRL scope gotcha |
| `FailureGallery` | 8 | eight flip cards: the mistake on the front, OpenSSL's and Go's error on the back |
| `TermReplay` | per data | a terminal that types out a demo; `replay="name"` reads [data/replays.ts](data/replays.ts) |

## Keeping the replays true

[data/replays.ts](data/replays.ts) holds the replay lines, `[click, kind, text]`. They are copied from real runs (the date is
in the file), shortened only where they show `…`. After a change to a demo script, run it, and copy the new lines. Do not
type output by hand. The numbers on the component slides (requests, counters, serials) come from the same runs.

## Files

- `slides.md`: the deck and the speaker notes
- `components/`: the animated components above
- `data/replays.ts`: replay data
- `styles/index.css`: theme (copied from the Keycloak_POC deck) plus the CA colours: root amber, edge orange,
  Kubernetes blue, mesh purple, internal green
- `slide-top.vue`: slide number, the CA-coloured progress bar, "↩ index" on backup slides
- `check-slides.mjs`: the Playwright check behind `make slides-check`
