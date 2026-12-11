# 07: Lifecycle and failure gallery

Run it:
- `make demo-lifecycle`: renewals, revocation, the mesh-anchor fix, and the Mesh CA rotation G1 → G2 → G1 with traffic running.
  It takes about 5 minutes (measured: 247 s with the anchor already narrow), mostly rolling restarts.
  - `SKIP_ROTATION=1` stops after the anchor fix (about 3 minutes).
  - `ROTATE_BACK=0` stays on G2.
  Script: [scripts/demo-lifecycle.sh](../scripts/demo-lifecycle.sh).
- `make demo-failures`: seven mistakes, each with the exact error from OpenSSL, Go and the Istio gateway.
  Script: [scripts/demo-failures.sh](../scripts/demo-failures.sh).

## The lifecycle, per CA

| Stage | Edge (step-ca, ACME) | Internal (cert-manager) | Mesh (istio-csr → cert-manager) |
| --- | --- | --- | --- |
| Issue | lego `run`, http-01 | Certificate → CertificateRequest → Secret | CSR from the istio-agent, checked against the ServiceAccount token |
| Lifetime | 10 min | 24 h (gateway), 30 d (VM certs) | 1 h |
| Renewal | lego at about ½ lifetime, timer every 60 s, deploy hook → HAProxy runtime API | `renewBefore` 8 h, new key every time | istio-agent at ½ lifetime (`SECRET_GRACE_PERIOD_RATIO=0.5`) |
| Reload | `set ssl cert` + `commit`: no reload, no dropped connection | SDS: the gateway serves the new cert without a restart | SDS, inside the sidecar |
| Revocation | CRL at `https://ca.pki.lab:9000/1.0/crl` (passive) | None | None: short lifetimes instead |
| Rotate the CA | Ceremony: new intermediate, restart step-ca | New key in Secret `internal-ca`; certs re-issue | Overlap → switch → retire (below) |

### Renewal: what the demo shows

- **ACME:** `journalctl -t lego-deploy` lists a new serial about every 5 minutes. The served serial is the newest one.
- **cert-manager:** the demo forces a renewal of `gw-pki-lab`, the way `cmctl renew` does: it adds the status condition `Issuing=True`.
  The revision goes 1 → 2, the gateway serves the new serial **without a restart**, and the LB still accepts it.
- **Istio:** the gateway's agent logs `generated new workload certificate … ttl=59m58s` for each renewal.

## Revocation with step-ca: it only works if the client asks

```
lego certificates revoke --cert.name app.pki.lab --reason 4     # ACME revokeCert to step-ca
curl https://ca.pki.lab:9000/crl                                 # step-ca regenerates the CRL on revoke
curl --cacert root.crt https://app.pki.lab/lb                    # still OK: curl never checks
curl --cacert root.crt --crlfile crl.pem https://app.pki.lab/lb  # (60) … certificate revoked (23)
openssl verify -crl_check -CRLfile crl.pem …                     # error 23 … certificate revoked
```

**Finding: a CRL has to match the certificate.** The first run failed with `different CRL scope (44)`. step-ca put
`https://ca.pki.lab/1.0/crl` into the CRL's critical *Issuing Distribution Point*: the default URL has no port, so it is wrong here.
The leaves had **no** CRL Distribution Point at all. OpenSSL then refuses to use the CRL for that cert. The fix has two parts:

- `ca.json`: `"crl": {"idpURL": "https://ca.pki.lab:9000/1.0/crl"}`;
- the leaf template `edge-leaf.tpl`: `"crlDistributionPoints": ["https://ca.pki.lab:9000/1.0/crl"]`.

Even then, **curl, Go and browsers do not fetch CRLs by themselves.** A revocation only protects a client that is configured to check.
That is why the edge uses 10-minute certs: when a key leaks, the risk ends at the next renewal. Revocation is the second
line of defence. lego archives the revoked cert, so the next `lego run` orders a new one.

## Fixing the phase 5 finding: a narrow mesh anchor

In phase 5 the mesh trusted **Root R1**, so a cert from the Internal CA with a SPIFFE URI was a valid mesh identity (doc 05, finding 4).
The fix: istio-csr pins **only Mesh CA G1** (Secret `istio-system/istio-root-ca`, key `ca.pem`). istio-csr distributes it as
`istio-ca-root-cert`, and the sidecars get it as `ROOTCA` at their next CSR, so a rolling restart follows.

- Envoy accepts an intermediate as its trust anchor (partial chain), so `leaf → G1` is enough.
- All current certs are G1-signed, so this switch needs **no** overlap: 0 failed requests.
- After it, the forged cert gets `alert unknown ca`, and `demo-mesh` reports "fixed".
- trust-manager still hands out R1 for everything else: the mesh is the only consumer with a narrower anchor.

The lab keeps this state after `make demo-lifecycle`, and `make istio-csr` keeps it too. `MESH_ANCHOR=root make istio-csr` brings the
finding back, for a demo. `make up` builds the phase 5 state (anchor R1), so the talk can show the problem before the fix.

**The cost of a narrow anchor:** rotating the Mesh CA is now a **trust-anchor rotation**, not a silent swap. With R1 as the anchor,
a new intermediate under R1 would be trusted at once. With G1 as the anchor, G2 must be distributed *before* it signs anything.

## Rotating the mesh intermediate: overlap, switch, retire

```
a) anchor = G1 + G2   → rolling restart     everyone trusts both, G1 still signs
b) issuer = G2        → re-issue istiod-tls, restart istio-csr + istiod, rolling restart
                                            new certs from G2, old G1 certs still trusted
c) anchor = G2        → rolling restart     G1 retired; a G1-signed cert gets "unknown ca"
```

The order is the whole trick: **trust before you sign, stop signing before you stop trusting.**
Measured, with a request every 0.3 s from the laptop through LB → gateway → web, plus client → web after each round:

| Round | Requests | Failed |
| --- | --- | --- |
| G1→G2 a) anchor = G1 + G2 | 127 | 0 |
| G1→G2 b) issuer = G2 | 130 | 0 |
| G1→G2 c) anchor = G2 | 132 | 0 |
| G2→G1 a) anchor = G2 + G1 | 123 | 0 |
| G2→G1 b) issuer = G1 | 114 | 0 |
| G2→G1 c) anchor = G1 | 126 | 0 |

**Not every lost request is a PKI problem.** Two earlier runs each lost 1 request in one round (a different round each time).
The loop now records the status and the body of a failed request, and that showed:

```
HTTP 503  upstream connect error or disconnect/reset before headers. retried and the latest reset reason: remote connection failure
HTTP 000  curl: (28) Operation timed out after 3002 milliseconds
```

A certificate problem would say `CERTIFICATE_VERIFY_FAILED` or `unknown ca`. This was the rolling restart: each app has one replica,
go-httpbin exits at once on SIGTERM, and the gateway still routed to the old pod for a moment. Two small fixes, both normal
production settings:
- the apps (`web`, `secure`) have `lifecycle.preStop.sleep: 5s`: the pod keeps serving until every Envoy has removed the endpoint;
- HAProxy's `gw_mtls` backend has `timeout connect 1s`, `retries 3`, `retry-on conn-failure`: a new connection that fails is
  tried again, and a request the gateway has already seen is never sent twice.

After the fixes: 0 failed requests in all six rounds above. The lesson for your own rotation: **measure with traffic, log the
error text, and read it before you blame the certificates.**

Points that are easy to miss:
- **istiod's own serving cert** (`istiod-tls`) also comes from `mesh-ca`. It must be re-issued in step b). Otherwise step c) breaks
  the sidecars' connection to istiod.
- **istio-csr's serving cert** is made at start-up from the issuer, so istio-csr is restarted in step b).
- **Sidecars only pick up a new ROOTCA with a new CSR.** The demo uses rolling restarts. Without them, the change spreads at the
  next renewal (half of 1 h).
- **G2 comes from a mini ceremony:** a new key, the same `mesh_ca` profile, signed by the offline root with its passphrase
  (`pki/mesh-g2/`, gitignored). Its name constraints are the same as G1's. `make istio-csr` only knows G1, so the demo rotates back by default.

Root rotation works the same way one level up: a trust-manager Bundle with **two sources** (R1 and R2), then re-issue the
intermediates under R2, then remove R1. The mesh does not even notice, because its anchor is now the intermediate.

## The failure gallery

Each case builds one mistake against a throwaway `openssl s_server` on 127.0.0.1, or against the Istio gateway.

| # | Mistake | curl / OpenSSL | Go `crypto/x509` | What it means |
| --- | --- | --- | --- | --- |
| 1 | Expired | `certificate has expired (10)` | `certificate has expired or is not yet valid: current time … is after …` | Renewal failed or did not reach the server |
| 2 | Wrong SAN | `no alternative certificate subject name matches target hostname 'api.pki.lab'` | `certificate is valid for svc.pki.lab, not api.pki.lab` | The CN is ignored; fix the name list, never use `-k` |
| 3 | Missing intermediate | `unable to get local issuer certificate (20)` | `certificate signed by unknown authority` | The server must send the full chain |
| 4 | Untrusted root | `self-signed certificate in certificate chain (19)` | `certificate signed by unknown authority` | Sending the root does not make it trusted |
| 5a | Server cert without serverAuth | `unsuitable certificate purpose (26)` | `certificate specifies an incompatible key usage` | Set usages explicitly |
| 5b | Client cert without clientAuth → MUTUAL gateway | `alert unsupported certificate` | – | Right name, wrong purpose: refused |
| 6 | Clock skew (cert starts in 2 h) | `certificate is not yet valid (9)` | `… is before …` | Check NTP on both sides; issuers backdate by 1–2 min |
| 7 | No client cert → MUTUAL gateway | `alert certificate required` (116) | – | Read it on the client as an alert |
| 7 | Expired client cert → MUTUAL gateway | `alert certificate expired` | – | |

**The server side of the same failures.** Istio exports only a small set of Envoy stats. The listener's TLS counters are not in it.
The gateway therefore gets a `proxyStatsMatcher` in [k8s/istio/gateway-values.yaml](../k8s/istio/gateway-values.yaml).
After cases 5b and 7:

```
fail_verify_error      0 -> 2      (wrong EKU, expired)
fail_verify_no_cert    3 -> 5      (no client cert)
```

The same stats include `ssl.certificate.<secret>.expiration_unix_time_seconds` for every cert the listener uses. That is a
ready-made expiry metric for alerting. Alert at `renewBefore`, not at expiry.

Two notes:
- curl sometimes reports `Broken pipe` instead of the alert. In TLS 1.3 the server sends its alert after the client has already
  sent Finished, and curl may be writing at that moment. `openssl s_client` always shows the alert.
- Name-constraint violations (a CA signing a name it may not) are in doc 01 and doc 04:
  `permitted subtree violation` in OpenSSL, `not authorized to sign for this name` in Go.

## Try it yourself

```bash
export KUBECONFIG=$PWD/.kube/config PATH=$PWD/bin:$PATH; . build/edge.env
multipass exec pki-lb -- sudo journalctl -t lego-deploy -n 5
kubectl -n istio-system get certificate gw-pki-lab -o yaml | grep -A6 '^status'
curl -s --cacert pki/root/root.crt --resolve ca.pki.lab:9000:$BRIDGE_IP https://ca.pki.lab:9000/crl | openssl crl -inform DER -noout -text
kubectl -n app get cm istio-ca-root-cert -o jsonpath='{.data.root-cert\.pem}' | openssl x509 -noout -subject
kubectl -n istio-system exec deploy/istio-ingressgateway -c istio-proxy -- pilot-agent request GET stats | grep '443.ssl'
```
