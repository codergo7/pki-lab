# The talk: "Who do you trust, and for what?"

An animated Slidev deck for the PKI lab: 50 main slides plus 9 backup slides. Estimated length:

- **about 80 minutes** with everything;
- **about 60 minutes** without the closer look at keys (slides 12–23: go from `/keys` to `/b0-words`);
- **about 50 minutes** for experts, without Part 0 (slides 5–24: go from `/basics` to `/foundations`).

Every live demo has a **replay slide** right after it. The replay types out real output from the lab's scripts, click by
click, so the talk still works when a demo or the Wi-Fi does not.

**Finding a slide.** Slide 2 (`/index`) lists every slide, grouped by part: click a title to jump, or type in its box to
filter. On any slide, **Ctrl K** (or **/**) opens a search over the slide text, the diagrams and the speaker notes:
↑ ↓ to choose, Enter to go, Esc to close. Typing a number or an alias (`31`, `/acme-ports`) jumps straight there. Neither
shows up in exported PDFs.

```bash
make slides          # from the repo root: presenter mode on http://localhost:3030 (npm ci on first use)
make slides-build    # static site in presentation/slidev/dist
make slides-check    # Playwright: screenshot every slide at every click, report layout problems
```

`make slides-check` writes `build/slides-shots/sNN-cKK.png` (slide NN after KK clicks). It fails when content leaves the
slide canvas or the page logs an error. `LAST=1 make slides-check` checks only the final click of each slide (faster);
`SLIDES=4-11 make slides-check` checks only those slides. The full check takes about 15 minutes.

## Structure

| Part | Slides | Live demo |
| --- | --- | --- |
| Opening | cover · index (`/index`) · "one expired cert is an outage" · agenda | – |
| Part 0: basics (`/basics`) | key pairs · certificate anatomy · what a PKI is · the TLS 1.3 handshake (+ mTLS) · six failure scenarios · renew / revoke / rotate · (a closer look) · cheat sheet | – |
| Part 0: a closer look (`/keys`) | symmetric keys · RSA key exchange · Diffie-Hellman · man in the middle · five CSRs · how a CA signs · how a client verifies · all keys in one picture · stolen keys · files on disk · quiz | – |
| Foundations | trust map · how a chain is checked · the hierarchy → replay | `make ceremony` |
| Platform | Kubernetes' four PKIs → replay · ACME at the edge · its ports (`/acme-ports`) · is port 80 fixed? → replay · cert-manager → replay | `demo-k8s-pki`, `demo-edge`, `demo-certmanager` |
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
| `KeyPair` | 6 | Bob's key pair; encrypt with the public key (Eve sees noise); sign with the private key; a changed message fails |
| `CertAnatomy` | 6 | passport ↔ X.509 field by field, with the values of the live `app.pki.lab` leaf; the issuer's stamp |
| `PkiFlow` | 6 | key pair → CSR → CA checks the name → certificate → client checks its trust store; a self-signed impostor fails |
| `TlsHandshake` | 7 | TLS 1.3 as a sequence diagram, one message per click, an explanation panel; the mTLS messages on the last click |
| `TlsScenarios` | 6 | four client checks as gates; six scenarios roll through them and stop at the failing gate, with the real error |
| `CertLifecycle` | 6 | timelines: renew with overlap, forgotten renewal, stolen key → revoke, short-lived certs |
| `FlowStage` | per flow | who holds which key and who sends what; `flow="symmetric"` (5), `rsakx` (6), `ecdhe` (5), `mitm` (5), `csr` (5), `keymap` (7) from [data/flows.ts](data/flows.ts) |
| `CaSigns` | 5 | contents → SHA-256 → sign with the CA private key → certificate; one changed letter |
| `CertVerify` | 6 | split, hash again, verify with the CA public key; changed name, fake CA with the same name, up the chain |
| `KeyTheft` | 5 | which key was stolen: the damage grows from one connection to everything |
| `KeyQuiz` | 6 | six flip cards: which key do you use? |
| `AcmePorts` | 5 | the ACME order as a port map: API :9000, DNS, the CA → TCP 80, HAProxy → lego 127.0.0.1:8888, blocked port 80 |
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
- `global-top.vue`: the Ctrl K search overlay and its 🔍 button
- `components/SlideIndex.vue`: the index slide
- `data/search.ts`: the search (all words must match; title hits rank first). The parts on the index come from
  `section:` in the frontmatter of the first slide of each part
- `vite.config.ts`: builds the search index from `slides.md`, the components and `data/*.ts`; Slidev leaves slide text
  and notes out of `slidev build`, so this keeps search working in the static site too
- `check-slides.mjs`: the Playwright check behind `make slides-check`
