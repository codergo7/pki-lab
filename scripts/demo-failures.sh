#!/usr/bin/env bash
# Demo: the failure gallery (phase 7). Doc: doc/07-lifecycle-and-failures.md
#
#   make demo-failures          press Enter between cases
#   make demo-failures AUTO=1   run straight through
#
# Each case builds ONE mistake, then shows the exact error from curl (OpenSSL) and from Go crypto/x509
# (x509check), and for the client-cert cases the TLS alert from the Istio gateway plus Envoy's own counters.
# The servers are throwaway "openssl s_server" processes on 127.0.0.1 (laptop only); the certs are
# signed by the Internal CA in ./pki and deleted at the end. Nothing in the cluster or the VM changes.
set -uo pipefail
. "$(dirname "$0")/lib.sh"

export KUBECONFIG="$LAB_ROOT/.kube/config"
ROOT_CRT="$LAB_ROOT/pki/root/root.crt"
INT="$LAB_ROOT/pki/internal/internal"
PORT="${PORT:-18443}"
[[ -f "$LAB_ROOT/build/edge.env" ]] || die "run 'make edge' first"
. "$LAB_ROOT/build/edge.env"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pki-demo-fail.XXXXXX")"
SRV_PID=""
stop_srv() { [[ -n "$SRV_PID" ]] && { kill "$SRV_PID" 2>/dev/null; wait "$SRV_PID" 2>/dev/null; }; SRV_PID=""; }
cleanup() { stop_srv; rm -rf "$WORK"; }
trap cleanup EXIT INT TERM

# leaf NAME EKU SAN [not_before not_after]: a cert from the Internal CA -> $WORK/NAME.{crt,key}
leaf() {
  local dates=(-days 1)
  [[ $# -ge 5 ]] && dates=(-not_before "$4" -not_after "$5")
  openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout "$WORK/$1.key" -subj "/CN=$1" -out "$WORK/$1.csr" 2>/dev/null
  printf 'basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=%s\nsubjectAltName=%s\n' "$2" "$3" > "$WORK/$1.ext"
  openssl x509 -req -in "$WORK/$1.csr" -CA "$INT.crt" -CAkey "$INT.key" "${dates[@]}" -extfile "$WORK/$1.ext" -out "$WORK/$1.crt" 2>/dev/null
}
# serve NAME CHAINFILE|-: openssl s_server on 127.0.0.1:$PORT with that leaf (and that chain, or none)
serve() {
  stop_srv
  local chain=(); [[ "$2" != - ]] && chain=(-cert_chain "$2")
  openssl s_server -accept "127.0.0.1:$PORT" -cert "$WORK/$1.crt" -key "$WORK/$1.key" "${chain[@]}" -www -quiet >/dev/null 2>&1 &
  SRV_PID=$!
  for _ in $(seq 1 30); do (echo > "/dev/tcp/127.0.0.1/$PORT") 2>/dev/null && return 0; sleep 0.1; done
}
# client HOST [curl args]: curl https://HOST:PORT/ against the local server; prints the error line
client() { local h="$1"; shift; curl -sS -o /dev/null --max-time 5 --resolve "$h:$PORT:127.0.0.1" "$@" "https://$h:$PORT/" 2>&1 | head -1; }
# gocheck HOST CERTFILE [extra]: what a Go client says about the same cert
gocheck() { local h="$1" f="$2"; shift 2; x509check -roots "$ROOT_CRT" -usage server -dns "$h" "$@" "$f" 2>&1 | head -1; }
# both LABEL CURL-REGEX GO-REGEX CURL-OUT GO-OUT
both() {
  info "curl/OpenSSL: ${YELLOW}$4${R}"
  info "Go x509:      ${YELLOW}$5${R}"
  ok=0; grep -Eq "$2" <<<"$4" && ok=1; check "$ok" "$1 (OpenSSL)"
  ok=0; grep -Eq "$3" <<<"$5" && ok=1; check "$ok" "$1 (Go)"
}
means() { info "${DIM}means: $1${R}"; }
chainfile() { cat "$WORK/$1.crt" "$INT.crt" > "$WORK/$1-full.pem"; echo "$WORK/$1-full.pem"; }

# Envoy counters of the gateway's :443 listener (fail_verify_no_cert, fail_verify_error, ...)
gw_stats() {
  kubectl -n istio-system exec deploy/istio-ingressgateway -c istio-proxy -- pilot-agent request GET stats 2>/dev/null \
    | grep -E '^listener\.0\.0\.0\.0_443\.ssl\.(fail_verify_no_cert|fail_verify_error|fail_verify_san|connection_error):' \
    | sed 's/^listener\.0\.0\.0\.0_443\.ssl\.//' | sort
}
gw() { curl -sS -o /dev/null -w '%{http_code}' --max-time 5 --cacert "$ROOT_CRT" --resolve "gw.pki.lab:443:$BRIDGE_IP" "$@" https://gw.pki.lab/get 2>&1 | tr '\n' ' '; }
alert() { grep -o -m1 -E 'alert [a-z ]+|Broken pipe' <<<"$1" | sed 's/ *$//' | head -1; }

echo "${B}PKI lab: the failure gallery. One mistake per case, the exact error, what it means.${R}"

# ---------------------------------------------------------------------------
step "Expired certificate" "Server cert valid from 2025-01-01 to 2025-01-02."
why "the most common outage in PKI. Not an attack: a missed renewal."
leaf expired serverAuth DNS:svc.pki.lab 20250101000000Z 20250102000000Z
serve expired "$INT.crt"
both "expired: refused" 'certificate has expired' 'expired' \
  "$(client svc.pki.lab --cacert "$ROOT_CRT")" "$(gocheck svc.pki.lab "$(chainfile expired)")"
means "renewal did not happen or did not reach the server. Check renewBefore, the ACME timer, the deploy hook."

# ---------------------------------------------------------------------------
step "Wrong name (SAN)" "Cert for svc.pki.lab, client asks for api.pki.lab (same IP)."
why "the chain is perfect, the CA is right, and it still fails: the name is what the client asked for."
leaf good serverAuth DNS:svc.pki.lab
serve good "$INT.crt"
both "wrong SAN: refused" "no alternative certificate subject name matches" 'valid for svc.pki.lab, not api.pki.lab' \
  "$(client api.pki.lab --cacert "$ROOT_CRT")" "$(gocheck api.pki.lab "$(chainfile good)")"
info "and the CN does not help: CN=good is ignored, only the SAN counts"
means "fix the name list in the Certificate (or the client's URL). Never 'fix' it with -k / insecureSkipVerify."

# ---------------------------------------------------------------------------
step "Missing intermediate" "The server sends only its leaf. The client has only the root."
why "works in a browser that cached the intermediate, fails in curl, Go and every container: the classic 'works on my machine'."
serve good -
cp "$WORK/good.crt" "$WORK/leafonly.pem"
both "missing intermediate: refused" 'unable to get local issuer certificate' 'signed by unknown authority' \
  "$(client svc.pki.lab --cacert "$ROOT_CRT")" "$(gocheck svc.pki.lab "$WORK/leafonly.pem")"
means "the SERVER must send leaf + intermediate (fullchain). Roots go to clients, intermediates come from servers."

# ---------------------------------------------------------------------------
step "Untrusted root" "Full chain sent, but the client uses the system trust store, which does not know Root R1."
why "sending the root along does not make it trusted: trust is the client's decision, never the server's."
cat "$INT.crt" "$ROOT_CRT" > "$WORK/int+root.pem"
serve good "$WORK/int+root.pem"
o1="$(client svc.pki.lab)"
# a Go client that trusts OTHER roots (like a public store): an unrelated throwaway root
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 1 -subj "/CN=Some Public Root" \
  -keyout "$WORK/other-root.key" -out "$WORK/other-root.crt" 2>/dev/null
o2="$(x509check -roots "$WORK/other-root.crt" -usage server -dns svc.pki.lab "$(chainfile good)" 2>&1 | head -1)"
both "untrusted root: refused" 'self-signed certificate in certificate chain|unable to get local issuer' 'unknown authority' "$o1" "$o2"
means "distribute the root: --cacert, the OS store, trust-manager Bundles. In the cluster that is pki-lab-roots."

# ---------------------------------------------------------------------------
step "Wrong EKU" "a) a server presents a clientAuth-only cert.  b) a client presents a serverAuth-only cert to the MUTUAL gateway."
why "EKU says what a key may be used for. A leaked client cert must not become a server cert, and the other way round."
leaf clientonly clientAuth DNS:svc.pki.lab
serve clientonly "$INT.crt"
both "a) server cert without serverAuth: refused" 'unsuitable certificate purpose|unsupported certificate purpose' 'incompatible key usage' \
  "$(client svc.pki.lab --cacert "$ROOT_CRT")" "$(gocheck svc.pki.lab "$(chainfile clientonly)")"
leaf lb-serveronly serverAuth DNS:lb.pki.lab
s0="$(gw_stats)"
out="$(gw --cert "$(chainfile lb-serveronly)" --key "$WORK/lb-serveronly.key")"
info "gateway, client cert lb.pki.lab with serverAuth only: ${YELLOW}$(alert "$out")${R}"
ok=0; [[ "$out" != *200* && -n "$(alert "$out")" ]] && ok=1; check "$ok" "b) client cert without clientAuth: the gateway refuses it, right name or not"
means "set usages explicitly in every cert-manager Certificate: [server auth] OR [client auth]."

# ---------------------------------------------------------------------------
step "Clock skew" "The cert starts in 2 hours: exactly what a client whose clock is 2 hours BEHIND sees for a fresh cert."
why "short-lived certs make clocks matter: a 10-minute cert is useless on a host that is 15 minutes off. Run NTP (chrony on the VM)."
nb="$(date -u -d '+2 hours' +%Y%m%d%H%M%SZ)"; na="$(date -u -d '+1 day' +%Y%m%d%H%M%SZ)"
leaf future serverAuth DNS:svc.pki.lab "$nb" "$na"
serve future "$INT.crt"
both "not yet valid: refused" 'certificate is not yet valid' 'not yet valid|is before' \
  "$(client svc.pki.lab --cacert "$ROOT_CRT")" "$(gocheck svc.pki.lab "$(chainfile future)")"
info "${DIM}issuers backdate notBefore for this reason: step-ca by 1 min, Istio by 2 min (see doc 05)${R}"
means "check time sync on BOTH sides before you suspect the CA."

# ---------------------------------------------------------------------------
step "Client certificate missing on MUTUAL" "Straight to the gateway, no client cert. Then with an expired one."
why "the error appears on the CLIENT as an alert; on the server it is a counter. Learn to read both."
stop_srv
out="$(printf 'GET /get HTTP/1.1\r\nHost: gw.pki.lab\r\n\r\n' | timeout 8 openssl s_client -quiet -connect "$BRIDGE_IP:443" -servername gw.pki.lab -CAfile "$ROOT_CRT" 2>&1)"
info "openssl, no client cert:  ${YELLOW}$(alert "$out")${R}"
ok=0; [[ "$(alert "$out")" == "alert certificate required" ]] && ok=1; check "$ok" "no client cert: TLS alert 116 'certificate required'"
info "curl, no client cert:     ${YELLOW}$(gw)${R}"
info "${DIM}(curl may report 'Broken pipe': in TLS 1.3 the alert arrives after the client already sent its Finished)${R}"
leaf lb-expired clientAuth DNS:lb.pki.lab 20250101000000Z 20250102000000Z
out="$(gw --cert "$(chainfile lb-expired)" --key "$WORK/lb-expired.key")"
info "curl, EXPIRED client cert: ${YELLOW}$(alert "$out")${R}"
ok=0; [[ "$(alert "$out")" == "alert certificate expired" ]] && ok=1; check "$ok" "expired client cert: alert 'certificate expired'"
sleep 1
s1="$(gw_stats)"
info "Envoy counters on the gateway's :443 listener (before -> after cases 5b and 7):"
join -a1 <(tr -d ' ' <<<"$s0" | tr ':' ' ') <(tr -d ' ' <<<"$s1" | tr ':' ' ') | awk '{printf "    %-22s %s -> %s\n", $1, $2, $3}'
d_nocert="$(join <(tr -d ' ' <<<"$s0" | tr ':' ' ') <(tr -d ' ' <<<"$s1" | tr ':' ' ') | awk '$1=="fail_verify_no_cert"{print $3-$2}')"
ok=0; [[ "${d_nocert:-0}" -ge 1 ]] && ok=1; check "$ok" "the gateway counted it: fail_verify_no_cert +${d_nocert:-0}"
means "a client-side alert names the reason; on the gateway look at ssl.fail_verify_* (istioctl / pilot-agent stats)."

summary
