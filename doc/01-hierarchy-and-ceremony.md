# 01: The hierarchy and the root ceremony

Run it: `make ceremony` (pauses between steps), or `make up` (no pauses).
Script: [scripts/ceremony.sh](../scripts/ceremony.sh). Policy: [ceremony/ca-profiles.cnf](../ceremony/ca-profiles.cnf).

## What you get

```
PKI Lab Root CA R1            ECDSA P-384, 10 y, pathlen:1, key encrypted, offline
├── PKI Lab Edge CA G1        P-256, 1 y   serverAuth only    DNS pki.lab           no IPs
├── PKI Lab Kubernetes CA G1  P-256, 2 y   server+client      cluster names + node/service/loopback IPs
├── PKI Lab Mesh CA G1        P-256, 1 y   server+client      URI spiffe://pki.lab, DNS istio-system.svc, no IPs
└── PKI Lab Internal CA G1    P-256, 1 y   server+client      DNS pki.lab, cluster.local, no IPs
```

`R1` and `G1` are generation numbers. When we rotate (phase 7), `G2` and `R2` appear next to them,
so you can always tell from the name which generation signed a certificate.

## Why one root and four intermediates

- **The root only signs intermediates.** It is used a few times a year, so it can stay offline.
  An offline key cannot be stolen over the network.
- **One intermediate per purpose.** Each has one job, one owner and one rotation schedule.
  If the mesh CA key leaks, the edge and the Kubernetes API are not affected.
- **Each consumer trusts the narrowest anchor.** The apiserver trusts *the Kubernetes CA* as its client CA, not the root.
  Step 9 of the ceremony proves why. A mesh certificate chains to the same root, so with `root.crt` as anchor it would
  authenticate as a Kubernetes user. With the Kubernetes CA as anchor, it is refused.

## The controls, and the exact error each one produces

| Control | Where | What a verifier says when it is violated |
| --- | --- | --- |
| `pathlen:0` on intermediates | basicConstraints | openssl `error 25 … path length constraint exceeded`; Go `too many intermediates for path length constraint` |
| Name constraints (permitted) | nameConstraints | openssl `error 47 … permitted subtree violation`; Go `… is not permitted by any constraint` |
| Name constraints (excluded) | nameConstraints | openssl `error 48 … excluded subtree violation`; Go `… is excluded by constraint "0.0.0.0/0"` |
| EKU on the CA ("EKU chaining") | extendedKeyUsage | openssl 3.5 `error 26 at 1 depth … unsuitable certificate purpose`; Go `certificate specifies an incompatible key usage` |
| Missing intermediate | (not sent) | openssl `error 20 … unable to get local issuer certificate`; Go `certificate signed by unknown authority` |

The ceremony triggers every one of them with throwaway leaves, using **two** libraries:
- `openssl verify`: OpenSSL, the library behind HAProxy and curl.
- `bin/x509check`: Go `crypto/x509`, behind kube-apiserver, cert-manager and istiod ([tools/x509check](../tools/x509check/main.go)).

They agree on all 57 checks. Envoy uses BoringSSL, a third implementation. We test it in phase 5.

### Things that surprised me (and will surprise your audience)

1. **A constraint only limits the name types it mentions.** A CA with only `permitted;URI:pki.lab` can still sign
   *any* DNS name. That is why the mesh profile also says `permitted;DNS:istio-system.svc`. The ceremony proves it:
   the mesh CA refuses `web.app.svc.cluster.local`.
2. **`DNS:pki.lab` covers the domain and all its subdomains.** A leading dot (`.pki.lab`) would mean subdomains only.
   URI constraints compare the *host* of the URI, so `URI:pki.lab` matches `spiffe://pki.lab/...` and not `spiffe://evil.lab/...`.
3. **OpenSSL writes IP constraints as `address/mask`, not CIDR.** "Every IPv6 address" is `::/::`, not `::/0`.
4. **EKU on a CA certificate is not in RFC 5280,** but OpenSSL and Go both enforce it. The edge CA can only make
   server certificates. A leaf that claims `clientAuth` too is still refused as a client.
   Note the depth: OpenSSL reports the error at depth **1** (the CA), not at the leaf.
5. **Error texts change between versions.** OpenSSL 1.1/3.0 printed "unsupported certificate purpose" and 3.5 prints
   "unsuitable certificate purpose". Scripts that grep error messages must allow both.
6. **Client certificates without a SAN pass name constraints.** Kubernetes identifies clients by CN/O
   (`CN=kubernetes-admin, O=kubeadm:cluster-admins`), so the Kubernetes CA's DNS/IP constraints do not limit *who* it can
   mint as a user. Name constraints protect server names, not RBAC identities.

## Lifetimes, and why the Kubernetes CA gets 2 years

A CA certificate should outlive the certificates it signs. kubeadm issues the apiserver and kubelet client certificates for
**1 year**. A 1-year Kubernetes CA would then sign certificates that outlive it, and they would stop verifying when the CA expires.
So the Kubernetes CA gets 2 years. The others sign leaves of 24 h or less, so 1 year is plenty.

## Where the keys are

| Key | At rest | Used by |
| --- | --- | --- |
| `pki/root/root.key` | encrypted (PKCS#8, AES-256), passphrase in `secrets/root.pass`* | you, only during the ceremony |
| `pki/edge/edge.key` | encrypted, passphrase in `secrets/edge.pass` | step-ca (phase 3) |
| `pki/kubernetes/kubernetes.key` | plain PEM, mode 0600 | kubeadm, kube-controller-manager (phase 2) |
| `pki/mesh/mesh.key` | plain PEM, mode 0600 | istiod (phase 5A), cert-manager (phase 5B) |
| `pki/internal/internal.key` | plain PEM, mode 0600 | cert-manager (phase 4) |

All `*.key`, `*.pass` and `secrets/` are in [.gitignore](../.gitignore). `make clean-pki CONFIRM=yes` deletes them.

\* **Lab shortcut.** When the ceremony runs without a terminal (`make up`), it generates the root passphrase and stores it in
`secrets/root.pass`, so later phases can run unattended. Run `make ceremony` interactively with no `secrets/root.pass`,
and it asks for the passphrase and does not store it. A real ceremony goes further:
- the root key is in an HSM or on an air-gapped machine;
- two or more people are present (M-of-N);
- the passphrase is split between them;
- every step is written in a signed log.

Why three keys are **not** encrypted: kubeadm, istiod and cert-manager must read their key unattended, at any time.
An encrypted file would need its passphrase stored next to it, and that protects nothing.
For those keys, the protection moves to *who can read the file or the Secret*: file mode, Kubernetes RBAC, etcd encryption.
That is the honest trade-off of an *online* CA.

## Idempotency

Re-running the ceremony never replaces a key. An intermediate is re-signed (same key, new serial) only when:
- it is missing;
- it does not chain to the current root;
- it expires within 30 days;
- its section in `ca-profiles.cnf` changed (the script stores a hash per CA);
- or you ask: `FORCE=mesh make ceremony`.

Re-signing with the same key keeps every leaf valid. The leaf's Authority Key Identifier is the hash of the CA's public key,
and that key did not change.

## Try it yourself

```bash
openssl x509 -in pki/edge/edge.crt -noout -text | sed -n '/X509v3 extensions/,$p'
openssl verify -CAfile pki/root/root.crt pki/mesh/mesh.crt
bin/x509check -roots pki/root/root.crt pki/internal/internal.crt
make show-pki
```
