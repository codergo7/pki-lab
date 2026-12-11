# 03: The edge: DNS, step-ca, the load balancer VM and ACME

Run it:
- `make edge` builds it. Script: [scripts/edge.sh](../scripts/edge.sh).
- `make demo-edge` runs flow 1 plus a live renewal. Script: [scripts/demo-edge.sh](../scripts/demo-edge.sh).
- `make demo-edge FORCE_RENEW=1` renews immediately instead of waiting. Use it in a talk.

## What runs where

```
laptop ── curl --cacert root.crt ──► app.pki.lab:443 (10.97.0.x)
                                       │
  ┌──────────── VM pki-lb (multipass, Ubuntu 26.04) ─────────────┐
  │ HAProxy 3.4 LTS   :80  /.well-known/acme-challenge → lego     │
  │                   :443 TLS, cert = leaf + Edge CA (+ key)     │
  │ lego v5 + systemd timer (60 s) → deploy hook → runtime API    │
  │ trust store: /usr/local/share/ca-certificates/pki-lab-root.crt│
  │ resolver: systemd-resolved, ~pki.lab → 10.97.0.1:1053         │
  └───────────────────────────────────────────────────────────────┘
        │ ACME https://ca.pki.lab:9000        ▲ http-01 check: GET app.pki.lab:80
        ▼                                     │
  host 10.97.0.1 (multipass bridge) ── published ports ──┐
  ┌──────── Docker network pki-lab 172.30.0.0/24 ───────┴───────────┐
  │ pki-dns  172.30.0.53  CoreDNS, zone pki.lab   (:1053 on bridge) │
  │ pki-ca   172.30.0.9   step-ca, Edge CA G1     (:9000 on bridge) │
  │ pki-lab-control-plane / -worker (kind)        (:443 on bridge)  │
  └─────────────────────────────────────────────────────────────────┘
```

Only the **Edge intermediate** is online, inside step-ca. Its key is encrypted (`pki/edge/edge.key`); step-ca reads
the password from `secrets/edge.pass`. Both files are mounted read-only. The root key is never mounted anywhere.

## The ACME flow, as seen in the logs

1. `lego run` creates an account key, then `POST new-order` for `app.pki.lab`. (Until phase 6 the order also held `pt.pki.lab`. Since then `pt` is TLS passthrough, so the LB holds no cert for it. lego renews a stored cert with its stored names, so `provision.sh` archives the stored cert when the name set changes.)
2. step-ca answers with **one http-01 challenge per name**. lego serves the tokens on `127.0.0.1:8888`, and HAProxy
   forwards `/.well-known/acme-challenge/` on port 80 there.
3. step-ca resolves `app.pki.lab` through `pki-dns` and fetches `http://app.pki.lab/.well-known/acme-challenge/<token>`.
   **This is the proof:** only whoever controls that name on port 80 can answer.
4. lego sends a CSR (`finalize`). The **private key is generated on the VM and never leaves it**.
5. The deploy hook ([vm/lego-deploy-haproxy](../vm/lego-deploy-haproxy)) writes leaf + intermediate + key to
   `/etc/haproxy/certs/app.pki.lab.pem`. Then it runs `set ssl cert` + `commit ssl cert` on the **HAProxy runtime API**.
   The cert changes in memory: no reload, no dropped connection. The demo shows **0 failed requests** during the swap.

## Choices, and why

| Choice | Why | Alternatives |
| --- | --- | --- |
| **lego** v5 as the ACME client | A single static binary, and every step is visible. Its renewal is based on the cert's lifetime, so it works for 10-minute certs as well as 90-day ones. The same client does Let's Encrypt DNS-01 with 100+ DNS providers. | **acme.sh**: has a built-in HAProxy deploy hook, but hides what it does. **certbot**: heavy, and renewal is configured in days. **HAProxy's built-in ACME client** (3.2+, experimental): no client to run at all, but you cannot see the client. |
| **http-01** | The LB already owns port 80. Nothing to configure in DNS. | **dns-01**: needed for wildcards and for hosts without inbound port 80. It needs an API on your DNS. **tls-alpn-01**: port 443 only, but the LB must answer the challenge on 443 itself. |
| **10-minute certs** (`EDGE_CERT_DURATION`, min 5m, max 24h) | So that a renewal happens during a demo. | Production: hours to days with an internal CA; 6–90 days with Let's Encrypt. |
| **Template: serverAuth only** ([step-ca/edge-leaf.tpl](../step-ca/edge-leaf.tpl)) | step-ca's default adds clientAuth. A server cert has no reason to be a client cert. The Edge CA's EKU blocks it anyway; the template makes the leaf say so too. | — |
| **HAProxy from the PPA** | Pins the 3.4 LTS branch, which runs until 2031. | Ubuntu's own package (an older branch). |
| **Pod DNS:** cluster CoreDNS forwards `pki.lab` to `172.30.0.53` | Pods need the same names as everyone else (phase 6). | — |

## Renewal, observed

The cert is valid for **11 minutes**: step-ca backdates `notBefore` by 1 minute against clock skew, then adds the 10-minute lifetime.
- **Timer:** it runs every 60 s.
- **Rule:** lego renews when about **half** the lifetime is left (short-lived certs; long ones renew at about 1/3).
- **ARI is not used:** step-ca 0.30.2 does not offer it, and lego logs
  `The server does not advertise a renewal info endpoint` and falls back to its own rule.

Observed: issued at 17:22:47, renewed automatically at 17:27:49, with 108 requests during the wait and 0 failed.

## Things that surprised me (talk material)

1. **The leaf has an empty subject.** lego v5 sends no CN, only SANs. RFC 5280 then requires the SAN extension to be
   **critical**, and it is. Clients have ignored the CN for years anyway.
2. **The server must send the intermediate.** HAProxy sends 2 certificates (leaf + Edge CA), never the root.
   Compare with the apiserver in [doc 02](02-kubernetes-pki.md), which sends only its leaf.
3. **A wrong name fails even with a perfect chain.** `lb.pki.lab` resolves to the same VM, but it is not in the SAN:
   `no alternative certificate subject name matches target hostname 'lb.pki.lab'`. Connecting by IP fails the same way.
4. **lego warns `EC256 … recommended to use at least EC384`.** P-256 is still fine for TLS. The warning shows lego v5's
   defaults moved, and it also offers ML-DSA (post-quantum) key types.

## Lab gotchas (all handled in the scripts)

| Symptom | Cause | Fix |
| --- | --- | --- |
| HAProxy 3.4 PPA returns 404 on Ubuntu 24.04 | The PPA builds 3.4 only for 26.04 (`resolute`) | VM image 26.04 |
| `apt`/`curl` hang in the VM | AAAA answers, but no IPv6 route on the multipass bridge | `gai.conf` prefers IPv4; `Acquire::ForceIPv4` |
| Bridge `mpqemubr0` not found | multipass 1.17 has zones: `mpqemubrzone1` | derive the bridge from `ip route get <vm-ip>` |
| The VM IP was read as `zone1` | multipass 1.17 added a Zone column to `--format csv` | use `--format json` |
| `multipass exec … > file` hangs | multipass 1.17 quirk with a regular-file stdout | always pipe: `multipass exec … \| cat` |
| `address already in use` on :5353 | 5353 is mDNS (avahi, Chrome); 53 on the bridge is multipass's dnsmasq | lab DNS on **:1053** |
| CoreDNS: `not a TTL: "pki.lab."` | `envsubst` also replaced `$ORIGIN` and `$TTL` | `envsubst '${VM_IP} ${BRIDGE_IP} ${SERIAL}'` |
| A container published on `0.0.0.0` | Bridge IP was empty → `-p :9000:9000` | scripts stop when an IP is empty; checks never pass on empty values |

## What changes with Let's Encrypt

| Topic | This lab (step-ca) | Let's Encrypt |
| --- | --- | --- |
| Names | `*.pki.lab`, private DNS | A **public domain** you control in public DNS |
| Who can validate | step-ca inside your network | LE's validators on the internet, **from several network locations** (multi-perspective validation). http-01 needs port 80 open to the world |
| No inbound port 80, or a wildcard | – | **dns-01**: lego writes a TXT record through your DNS provider's API (`--dns <provider>`). The DNS API token becomes a secret worth protecting. |
| Lifetime | 10 min (our choice) | 90 days by default. **Short-lived 6-day certs** with the `shortlived` profile (`lego --profile shortlived`). LE plans to shorten the default lifetime step by step. Check the current values on letsencrypt.org |
| Renewal timing | lego's own rule (no ARI) | **ARI** (RFC 9773): LE tells the client when to renew. lego uses it automatically, so keep the random sleep (do not use `--no-random-sleep` in production) |
| Rate limits | none | Limits per registered domain, per exact set of names, and on failed validations. **Develop against staging** (`--server letsencrypt-staging`), whose root is not trusted by browsers |
| Revocation | step-ca: passive revocation + CRL (phase 7) | LE has **ended OCSP**. Revocation is published by CRL; browsers use their own CRL-based systems. Short lifetimes are the real answer |
| Trust | `root.crt` you distribute yourself | Already in every OS/browser trust store, so you change nothing on clients |
| Account | `ops@pki.lab`, no EAB | Email optional. Some public CAs (ZeroSSL, Google) require **EAB** (`--eab --eab.kid --eab.hmac`) |

In lego, moving to LE changes **only the server URL** and the challenge flags. The hook, the timer and HAProxy stay the same.

## Try it yourself

```bash
. build/edge.env
dig @$BRIDGE_IP -p $DNS_PORT app.pki.lab
curl --cacert pki/root/root.crt --resolve app.pki.lab:443:$VM_IP https://app.pki.lab/lb     # /lb is answered by HAProxy itself; other paths go to the cluster (phase 6)
openssl s_client -connect $VM_IP:443 -servername app.pki.lab -showcerts </dev/null | grep -E ' s:| i:'
multipass exec pki-lb -- sudo journalctl -u lego-renew.service -f -o cat    # watch the renewals
docker logs -f pki-ca | grep acme                                          # the CA side
```
