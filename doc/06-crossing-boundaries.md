# 06: Crossing boundaries: LB → gateway, out-of-mesh pods, external services

Run it:
- `make flows` sets up everything. Script: [scripts/flows.sh](../scripts/flows.sh).
- `make demo-flows` runs the guided demo. Script: [scripts/demo-flows.sh](../scripts/demo-flows.sh).

Manifests: [k8s/flows/](../k8s/flows/). LB config: [vm/haproxy.cfg](../vm/haproxy.cfg) and [vm/haproxy-push-cert](../vm/haproxy-push-cert).

Every flow in this phase crosses a line where two trust systems meet: the edge and the cluster, the mesh and a pod
without a sidecar, the mesh and a server outside it. On each line, one question decides the design:
**who checks whom, and against which anchor?**

## The flows at a glance

```
laptop ──TLS (Edge CA: app.pki.lab)──▶ HAProxy ──mTLS (server: gw.pki.lab, client: lb.pki.lab; Internal CA)──▶ gateway ──mesh mTLS──▶ web
laptop ──TLS (Internal CA: pt.pki.lab, end to end)─▶ HAProxy (SNI only) ─▶ gateway (SNI only) ─▶ mesh mTLS ─▶ secure (terminates TLS)
legacy/curl (no sidecar) ──mTLS (client: curl.legacy.svc.cluster.local)──▶ gateway ──▶ web
client ──plain HTTP──▶ its sidecar ──mTLS (client: client.app.svc.cluster.local; server: ext.pki.lab)──▶ HAProxy :8443 on the VM
```

| Flow | Server cert | Client cert | Client CA (who checks the client) | Server anchor (who checks the server) |
| --- | --- | --- | --- | --- |
| 2a laptop → LB | `app.pki.lab`, Edge CA (ACME) | – | – | Root R1 (laptop `--cacert`) |
| 2a LB → gateway | `gw.pki.lab`, Internal CA | `lb.pki.lab`, Internal CA | **Internal CA only** (`gw-pki-lab-tls-cacert`) + SAN allow-list | Root R1 + `verifyhost gw.pki.lab` (HAProxy limit, see below) |
| 2b passthrough | `pt.pki.lab`, Internal CA, held by the pod | – | – | Root R1 (laptop) |
| 4 legacy → gateway | `gw.pki.lab` | `curl.legacy.svc.cluster.local`, Internal CA | Internal CA only + SAN allow-list | Root R1 from trust-manager (`/trust/root.crt`) |
| 5 mesh → ext | `ext.pki.lab`, Internal CA | `client.app.svc.cluster.local`, Internal CA | HAProxy: Root R1 + issuer rule | **Internal CA only** (`ext-client-cacert`) + SAN `ext.pki.lab` |

All five certificates come from the Internal CA through cert-manager ([k8s/flows/certs.yaml](../k8s/flows/certs.yaml)).
Each one has explicit usages: **client auth OR server auth, never both.**

## Flow 2a: re-encrypt with mutual TLS

HAProxy terminates the laptop's TLS with the edge cert. It answers `/lb` itself, and forwards everything else to the gateway in a **new**
TLS session, in which:

- HAProxy checks the gateway: `ssl verify required ca-file <root> verifyhost gw.pki.lab sni str(gw.pki.lab)`;
- HAProxy proves itself: `crt /etc/haproxy/pki/lb-client.pem` (`lb.pki.lab`, clientAuth only);
- the Gateway server is `tls.mode: MUTUAL` with `subjectAltNames: [lb.pki.lab, curl.legacy.svc.cluster.local]`.

The gateway passes the verified client cert on. `web` receives an XFCC header with **one element per hop**:

```
Hash=…;Cert="<LB cert>";Subject="CN=lb.pki.lab";URI=;DNS=lb.pki.lab                                  ← the gateway saw the LB
By=spiffe://pki.lab/ns/app/sa/web;…;URI=spiffe://pki.lab/ns/istio-system/sa/istio-ingressgateway     ← web saw the gateway
```

Because the LB decrypts, it can also add `X-Forwarded-For` and `X-Forwarded-Proto`.

### Who gets through the gateway: measured

| Client cert | Result | Why |
| --- | --- | --- |
| none | TLS alert 116 `certificate required` | MUTUAL |
| Mesh CA, `spiffe://…` | `alert unknown ca` | Client CA is the Internal CA only |
| **Kubernetes CA**, `curl.legacy.svc.cluster.local` (an allowed name) | `alert unknown ca` | Same |
| Internal CA, `other.pki.lab` | `alert certificate unknown` | Right CA, name not in `subjectAltNames` |
| Internal CA, `lb.pki.lab` | **200** | Right CA, right name |
| *without the `-cacert` Secret:* Kubernetes CA, allowed name | **200** | The client CA falls back to `ca.crt` of the main Secret, which is the root |
| *without the `-cacert` Secret:* Mesh CA | `alert certificate unknown` | The chain passes now; only the SAN allow-list stops it |

**Finding: cert-manager puts the root into `ca.crt`.** The CA issuer writes the issuer's root into every Secret's `ca.crt`. For a
MUTUAL gateway, Istio uses that `ca.crt` as the client CA, unless a Secret `<credentialName>-cacert` exists. The latter wins. Without it,
every CA under R1 can make client certs for the gateway. That includes the Kubernetes CA, which signs every CSR the API server approves
for the signer `kubernetes.io/kube-apiserver-client`. The `subjectAltNames` list is a second line of defence, not a replacement.

**The name is the identity.** Anyone who can get an Internal CA cert named `lb.pki.lab` *is* the LB for the gateway.
Who may request which name is the real access control. Use cert-manager approver-policy for that (doc 04).

### HAProxy cannot anchor on an intermediate

The gateway (Envoy) accepted the Internal CA alone as its client CA. HAProxy cannot do the same for the server cert:

```
openssl s_client -CAfile internal.crt …                  → Verify return code: 2 (unable to get issuer certificate)
openssl s_client -CAfile internal.crt -partial_chain …   → Verify return code: 0 (ok)
HAProxy  ca-file internal.crt                             → 503, termination state SC-- (handshake failed)
```

OpenSSL accepts only a self-signed anchor, unless the application sets `X509_V_FLAG_PARTIAL_CHAIN`. HAProxy 3.4 has no option for it
(there is no "partial" in its configuration manual). So HAProxy's `ca-file` is the **root**, and `verifyhost gw.pki.lab` checks the name.
The cost: any CA under R1 that may issue `gw.pki.lab` is accepted here. The Edge CA may, through ACME, if someone can answer http-01 for
`gw.pki.lab`. Mitigations: restrict names per provisioner in step-ca (an x509 policy on the ACME provisioner), and check the issuer
where the software allows it. HAProxy's `ext` frontend does that for **client** certs with a rule on `ssl_c_i_dn(CN)`.

## Flow 2b: TLS passthrough

```
frontend tls_router   (mode tcp, bind :443)
    tcp-request inspect-delay 5s
    tcp-request content accept if { req.ssl_hello_type 1 }
    use_backend pt_passthrough if { req.ssl_sni -i pt.pki.lab }   # bytes go to the gateway untouched
    default_backend to_terminate                                   # -> abns@tls-terminate (the https frontend)
```

The gateway has a second server, `pt.pki.lab` with `tls.mode: PASSTHROUGH`, and a VirtualService `tls` route on `sniHosts`.
The backend `app/secure` (go-httpbin) terminates TLS with its own cert, `pt.pki.lab` from the Internal CA.
It still has a sidecar: the client's TLS travels *inside* the mesh mTLS between the gateway and the pod.

Same IP, same port, two certs:

```
SNI app.pki.lab -> issuer PKI Lab Edge CA G1      DNS:app.pki.lab   (HAProxy's cert)
SNI pt.pki.lab  -> issuer PKI Lab Internal CA G1  DNS:pt.pki.lab    (the pod's cert)
```

| | Re-encrypt (`app.pki.lab`) | Passthrough (`pt.pki.lab`) |
| --- | --- | --- |
| Who holds the public-facing key | The LB | The pod |
| LB sees HTTP: paths, headers, WAF, `X-Forwarded-For` | Yes | **No**: `secure` saw only `Accept Host User-Agent` |
| Client cert from the browser | Ends at the LB | Reaches the pod |
| Cert renewal | ACME at the LB (10 min here) | cert-manager in the cluster; **go-httpbin reads its cert only at start**, so the pod must restart after a renewal |
| Public trust | Edge CA, could be a public CA | The pod's CA must be trusted by every client |
| Routing | Anything HTTP | SNI only |

The edge cert used to contain `pt.pki.lab` as well (phase 3). It is gone now: the LB never uses a cert for a passthrough name.

## Flow 4: a pod outside the mesh

| | Direct call | Through the gateway with a client cert (**right fix**) | PERMISSIVE on web's port 8080 (**risky fix**) |
| --- | --- | --- | --- |
| Result | `Connection reset by peer` (STRICT) | 200 | 200 |
| Encryption | – | mTLS to the gateway, mesh mTLS after it | **None** |
| What `web` knows about the caller | – | The caller's cert in XFCC (`CN=curl.legacy.svc.cluster.local`) | **Nothing**: no XFCC; every pod in the cluster looks the same |
| AuthorizationPolicy on the caller | – | Possible | Impossible (no principal) |

`legacy/curl` mounts two things, both optional so the pod also starts in phase 5:
- Secret `legacy-client` from cert-manager. The kubelet updates the files on renewal, and curl reads them on every call.
- ConfigMap `pki-lab-roots` from trust-manager.

PERMISSIVE is per **workload and port** (`selector` + `portLevelMtls`), never mesh-wide. The demo adds it and removes it again.

## Flow 5: mesh → external service (TLS origination)

The app calls `http://ext.pki.lab/` in plain HTTP. A ServiceEntry maps port 80 to `targetPort: 8443`. A DestinationRule tells the
sidecar to open **mutual TLS**:

```yaml
workloadSelector: {matchLabels: {app: client}}
trafficPolicy:
  portLevelSettings:
    - port: {number: 80}
      tls: {mode: MUTUAL, credentialName: ext-client, sni: ext.pki.lab, subjectAltNames: [ext.pki.lab]}
```

HAProxy on the VM answers: `ext.pki.lab: hello client CN=client.app.svc.cluster.local issuer CN=PKI Lab Internal CA G1 over TLSv1.3`.
Without the DestinationRule, the sidecar sends plain HTTP to a TLS port and the call fails
(`upstream connect error … connection termination`). That is visible, which is good.

Three things that cost time, all of them important:

1. **`credentialName` at a sidecar needs a `workloadSelector`.** Without one, Istio applies it at **gateways** only. The sidecar then
   sends plain text, with no error at the sidecar. The ingress gateway logged `secret istio-system/ext-client not found` instead.
   This is documented on the DestinationRule reference page.
2. **istiod authorises the sidecar against Kubernetes RBAC.** It serves the Secret only if the workload's ServiceAccount may
   **list** Secrets in its namespace. Before that: `proxy … attempted to access unauthorized certificates ext-client: client/app is not
   authorized to read secrets`, and the secret stays `WARMING`. A `get` on the two Secrets by name was **not** enough, and neither
   was `get,list,watch` granted after the first denial. istiod caches the "no" for a while. So the RBAC is applied *before* the DestinationRule.
3. **That RBAC is a real cost.** The sidecar and the app share one ServiceAccount token. With `list` on Secrets, the **app container**
   read every Secret in `app`, including `pt-pki-lab`: the private key of *another* workload's server cert.
   Better options:
   - an **egress gateway** that holds the client key in its own namespace (Istio's recommended pattern for this);
   - a namespace per workload;
   - mounting the cert as files (`caCertificates`/`clientCertificate` paths) instead of `credentialName`.

The server is checked against **the Internal CA only** (`ext-client-cacert`, the same `-cacert` convention), plus the SAN `ext.pki.lab`.

## Delivering certs to a machine outside the cluster

`lb-client` and `ext-pki-lab` live in namespace `pki-edge`. cert-manager renews them, but nothing carries them to the VM by itself.
`make flows` copies them out of the Secrets through `build/vm-push/` (gitignored, deleted at once) and calls
`haproxy-push-cert`. That script uses the same runtime-API swap (`set ssl cert` + `commit ssl cert`) as the lego hook,
for server certs (`bind … crt`) and client certs (`server … crt`) alike. The check compares the serial in the Secret with
`show ssl cert` in the running HAProxy.

The lifetime is therefore 30 days, with renewal 10 days before expiry, and a rerun of `make flows` pushes the fresh copy.
In production, close this gap:
- let the VM get its own client cert from a CA it can reach (step-ca with a clientAuth provisioner, or Vault);
- or run a pull agent on the VM.

A push from the cluster means that something with cluster credentials can write to the LB.

## Stretch goal: the VM as a mesh member (not done)

A WorkloadEntry would give the VM a SPIFFE identity, so the LB → gateway hop could use mesh mTLS. It needs:
- the Istio agent and Envoy installed on the VM;
- a bootstrap token, and istiod reachable from the VM (east-west gateway or an exposed 15012);
- mesh DNS on the VM;
- a WorkloadGroup, plus the mesh root in the VM's Envoy;
- keeping all of that in sync.

That is a second control-plane integration, bigger than this whole phase. For an LB, a cert from the Internal CA is simpler and
easier to audit. A mesh identity for the LB would also put the LB inside every AuthorizationPolicy decision, which is rarely wanted.

## Gotchas met while building this phase

| Symptom | Cause | Fix |
| --- | --- | --- |
| HAProxy → gateway 503, `SC--` | Intermediate as `ca-file`: OpenSSL needs partial chain; HAProxy has no switch | Root as `ca-file` + `verifyhost` |
| `multipass transfer` copies nothing, no error | The snap cannot read `/tmp` | Stage files under `$HOME` (`build/`) |
| `multipass exec` never returns | A background process keeps stdout open | `systemd-run` for test daemons |
| Edge cert still has `pt.pki.lab` after changing `LEGO_DOMAINS` | lego renews with the names stored in the cert | Archive the stored cert when the name set changes |
| Pods of `secure` never created | ServiceAccount missing (`error looking up service account`) | Add it; the script now checks the rollout |
| Sidecar sends plain text to ext | `credentialName` without `workloadSelector` | Add the selector |
| `ext-client` stays WARMING | istiod's RBAC check needs `list` on Secrets | Role with `list` before the DestinationRule |
| curl says `Broken pipe` instead of the alert | TLS 1.3: the server's alert comes after the client's Finished | `openssl s_client` reads the alert |
| `show ssl cert` over `multipass exec` prints nothing | The `vm()` helper reads stdin from `/dev/null` | Pipe inside the VM: `sh -c "echo … \| socat …"` |

## Try it yourself

```bash
export KUBECONFIG=$PWD/.kube/config PATH=$PWD/bin:$PATH; . build/edge.env
curl --cacert pki/root/root.crt --resolve app.pki.lab:443:$VM_IP https://app.pki.lab/headers
curl --cacert pki/root/root.crt --resolve pt.pki.lab:443:$VM_IP  https://pt.pki.lab/headers
openssl s_client -connect $VM_IP:443 -servername pt.pki.lab </dev/null | openssl x509 -noout -issuer
curl --cacert pki/root/root.crt --resolve gw.pki.lab:443:$BRIDGE_IP https://gw.pki.lab/      # refused: MUTUAL
kubectl -n app exec deploy/client -c curl -- curl -s http://ext.pki.lab/
istioctl proxy-config secret deploy/client -n app
multipass exec pki-lb -- sudo sh -c "echo 'show ssl cert' | socat - UNIX-CONNECT:/run/haproxy/admin.sock"
```
