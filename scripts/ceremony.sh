#!/usr/bin/env bash
# The root "ceremony": create the offline root CA and sign the four
# purpose-specific intermediates, then PROVE the policy with throwaway leaves.
# Doc: doc/01-hierarchy-and-ceremony.md
#
#   make ceremony            press Enter between steps
#   make ceremony AUTO=1     run straight through
#   FORCE=mesh make ceremony re-sign one intermediate (same key) even if it is still valid
#
# Idempotent: existing keys are never replaced. An intermediate is re-signed only
# when it is missing, does not chain to the root, expires within 30 days, or its
# profile in ceremony/ca-profiles.cnf changed.
set -uo pipefail
. "$(dirname "$0")/lib.sh"

PKI="$LAB_ROOT/pki"
SECRETS="$LAB_ROOT/secrets"
CNF="$LAB_ROOT/ceremony/ca-profiles.cnf"
ROOT_DAYS=3650
FORCE="${FORCE:-}"

# name | subject CN | days | encrypt key at rest? | profile section prefix
CAS=(edge kubernetes mesh internal)
declare -A CN=(
  [edge]="PKI Lab Edge CA G1"           [kubernetes]="PKI Lab Kubernetes CA G1"
  [mesh]="PKI Lab Mesh CA G1"           [internal]="PKI Lab Internal CA G1")
declare -A DAYS=([edge]=365 [kubernetes]=730 [mesh]=365 [internal]=365)
declare -A ENCRYPT=([edge]=1 [kubernetes]=0 [mesh]=0 [internal]=0)
declare -A USER_OF=(
  [edge]="step-ca (decrypts it with secrets/edge.pass)"
  [kubernetes]="kubeadm + kube-controller-manager (plain PEM, file mode 0600)"
  [mesh]="istiod via Secret istio-system/cacerts (phase A), cert-manager (phase B)"
  [internal]="cert-manager via Secret cert-manager/internal-ca")

umask 077
WORK="$(mktemp -d "${TMPDIR:-/tmp}/pki-ceremony.XXXXXX")"
cleanup() { rm -rf "$WORK"; }
trap cleanup EXIT INT TERM

serial() { echo "0x$(openssl rand -hex 16)"; }
# passin_for PREFIX: openssl -passin args for a key at PREFIX.key, if it is encrypted
passin_for() {
  local n; n="$(basename "$1")"
  if [[ "$n" == root ]]; then echo "-passin file:$ROOT_PASS_FILE"
  elif [[ -f "$SECRETS/$n.pass" ]]; then echo "-passin file:$SECRETS/$n.pass"; fi
}
# profile_hash NAME: hash of the [ NAME_* ] sections in the profile file
profile_hash() {
  # only the settings count: comments and blank lines may change without a re-sign
  awk -v p="[ ${1}_" 'index($0,"[ ")==1 {on = (index($0,p)==1)} on && !/^[[:space:]]*(#|$)/' "$CNF" | sha256sum | cut -c1-16
}

echo "${B}PKI lab: root + intermediates ceremony${R}"
echo "${DIM}Workspace for throwaway test certs: $WORK (removed on exit)${R}"

# ---------------------------------------------------------------------------
step "Preflight: tools, folders and .gitignore" \
  "Private keys go to pki/<ca>/*.key, passphrases to secrets/. Both must be ignored by git."
why "a CA key in version control is a compromised CA. Check this BEFORE the first key exists."
command -v openssl >/dev/null || die "openssl not found"
[[ -x "$LAB_ROOT/bin/x509check" ]] || die "bin/x509check missing: run 'make tools'"
info "openssl: $(openssl version)"
mkdir -p "$PKI/root" "$SECRETS" && chmod 700 "$PKI/root" "$SECRETS"
for n in "${CAS[@]}"; do mkdir -p "$PKI/$n"; done
ok=1
for pat in '*.key' 'secrets/' '*.pass'; do grep -qxF "$pat" "$LAB_ROOT/.gitignore" 2>/dev/null || ok=0; done
check "$ok" ".gitignore ignores *.key, *.pass and secrets/"

# ---------------------------------------------------------------------------
step "The root passphrase" \
  "The root key is encrypted (AES-256, PKCS#8). The passphrase unlocks it for this run only."
why "an offline root is protected by two things: where the file is, and a secret that is not next to it."
ROOT_PASS_FILE="$SECRETS/root.pass"
if [[ -f "$ROOT_PASS_FILE" ]]; then
  info "using $ROOT_PASS_FILE"
elif [[ "$AUTO" != 1 && -t 0 ]]; then
  ROOT_PASS_FILE="$WORK/root.pass"
  read -r -s -p "  Root passphrase: " p1; echo
  if [[ ! -f "$PKI/root/root.key" ]]; then read -r -s -p "  Repeat: " p2; echo; [[ "$p1" == "$p2" ]] || die "passphrases differ"; fi
  (( ${#p1} >= 12 )) || die "use at least 12 characters"
  printf '%s' "$p1" > "$ROOT_PASS_FILE"; unset p1 p2
  info "kept in a temp file for this run only (not stored)"
elif [[ ! -f "$PKI/root/root.key" ]]; then
  openssl rand -base64 32 | tr -d '\n' > "$ROOT_PASS_FILE"
  echo "  ${YELLOW}Non-interactive run: generated a random passphrase in secrets/root.pass (lab shortcut;${R}"
  echo "  ${YELLOW}a real ceremony never stores it next to the key).${R}"
else
  die "root.key exists but no passphrase: create secrets/root.pass or run interactively"
fi

# ---------------------------------------------------------------------------
step "Create the root CA (once)" \
  "ECDSA P-384, 10 years, self-signed, basicConstraints CA:true pathlen:1."
why "the root is the only thing every client must trust. It changes rarely, so it gets the longest life and the strongest key."
if [[ -f "$PKI/root/root.key" && -f "$PKI/root/root.crt" ]]; then
  info "root exists, keeping it: $(openssl x509 -in "$PKI/root/root.crt" -noout -subject -enddate | paste -sd' ')"
else
  show_cmd "openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-384 -aes-256-cbc -out pki/root/root.key"
  openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-384 -aes-256-cbc \
    -pass "file:$ROOT_PASS_FILE" -out "$PKI/root/root.key" || die "root key generation failed"
  show_cmd "openssl req -x509 -new -key root.key -days $ROOT_DAYS -sha384 -extensions root_ca ..."
  openssl req -x509 -new -key "$PKI/root/root.key" -passin "file:$ROOT_PASS_FILE" \
    -subj "/O=PKI Lab/CN=PKI Lab Root CA R1" -days "$ROOT_DAYS" -sha384 -set_serial "$(serial)" \
    -config "$CNF" -extensions root_ca -out "$PKI/root/root.crt" || die "root cert creation failed"
  chmod 644 "$PKI/root/root.crt"
fi
expect_ok "root key opens with the passphrase" openssl pkey -in "$PKI/root/root.key" -passin "file:$ROOT_PASS_FILE" -noout
ok=0; head -1 "$PKI/root/root.key" | grep -q 'ENCRYPTED PRIVATE KEY' && ok=1
check "$ok" "root key is encrypted at rest (BEGIN ENCRYPTED PRIVATE KEY)"
expect_ok "root is self-signed and valid" openssl verify -CAfile "$PKI/root/root.crt" "$PKI/root/root.crt"

# ---------------------------------------------------------------------------
step "Sign the four intermediates" \
  "Each CA has its own key, its own profile (ceremony/ca-profiles.cnf) and one job."
why "one CA per purpose: a leak or a rotation stays inside one trust domain, and every consumer can trust only the CA it needs."
for n in "${CAS[@]}"; do
  d="$PKI/$n"; key="$d/$n.key"; crt="$d/$n.crt"; h="$(profile_hash "$n")"
  if [[ ! -f "$key" ]]; then
    if [[ "${ENCRYPT[$n]}" == 1 ]]; then
      [[ -f "$SECRETS/$n.pass" ]] || openssl rand -base64 32 | tr -d '\n' > "$SECRETS/$n.pass"
      openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -aes-256-cbc -pass "file:$SECRETS/$n.pass" -out "$key"
    else
      openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$key"
    fi
    info "${GREEN}new key${R}  pki/$n/$n.key"
  fi
  reason=""
  if [[ ! -f "$crt" ]]; then reason="missing"
  elif ! openssl verify -CAfile "$PKI/root/root.crt" "$crt" >/dev/null 2>&1; then reason="does not chain to the current root"
  elif ! openssl x509 -in "$crt" -noout -checkend $((30*86400)) >/dev/null; then reason="expires within 30 days"
  elif [[ "$(cat "$d/profile.sha256" 2>/dev/null)" != "$h" ]]; then reason="profile changed"
  elif [[ ",$FORCE," == *",$n,"* ]]; then reason="FORCE"
  fi
  if [[ -z "$reason" ]]; then
    info "keep     $n: $(openssl x509 -in "$crt" -noout -enddate)"
    continue
  fi
  # shellcheck disable=SC2046
  openssl req -new -key "$key" $(passin_for "$d/$n") -subj "/O=PKI Lab/OU=$n/CN=${CN[$n]}" -out "$WORK/$n.csr" \
    && openssl x509 -req -in "$WORK/$n.csr" -CA "$PKI/root/root.crt" -CAkey "$PKI/root/root.key" \
         -passin "file:$ROOT_PASS_FILE" -set_serial "$(serial)" -days "${DAYS[$n]}" -sha384 \
         -extfile "$CNF" -extensions "${n}_ca" -out "$crt" 2>"$WORK/err" \
    || { cat "$WORK/err"; die "signing $n failed"; }
  cat "$crt" "$PKI/root/root.crt" > "$d/$n-chain.pem"
  echo "$h" > "$d/profile.sha256"
  chmod 644 "$crt" "$d/$n-chain.pem"
  info "${GREEN}signed${R}   $n ($reason), ${DAYS[$n]} days"
done

# ---------------------------------------------------------------------------
step "Inspect the policy that is now baked into each certificate" \
  "basicConstraints (pathlen), extendedKeyUsage and nameConstraints, as a verifier sees them."
why "the profile file is your intent; the certificate is what clients enforce. Always read the certificate."
for n in root "${CAS[@]}"; do
  f="$PKI/$n/$n.crt"
  echo "  ${B}${BLUE}$(openssl x509 -in "$f" -noout -subject -nameopt multiline | awk -F'= ' '/commonName/{print $2}')${R}  ${DIM}$(openssl x509 -in "$f" -noout -enddate)${R}"
  openssl x509 -in "$f" -noout -ext basicConstraints,extendedKeyUsage,nameConstraints 2>/dev/null | awk '
    /Basic Constraints/   {k="pathlen  "; next}
    /Extended Key Usage/  {k="EKU      "; next}
    /Name Constraints/    {k="";          next}
    /Permitted:/          {k="permitted"; next}
    /Excluded:/           {k="excluded "; next}
    { gsub(/^ +| +$/, ""); v=$0
      if (v ~ /^IP:0.0.0.0\/0.0.0.0$/) v="IP:any IPv4"
      if (v ~ /^IP:0:0:0:0:0:0:0:0\/0:0:0:0:0:0:0:0$/) v="IP:any IPv6"
      if (k in seen) line[k] = line[k] ", " v; else { seen[k]=1; line[k]=v; order[++n]=k } }
    END { for (i=1;i<=n;i++) printf "      %s %s\n", order[i], line[order[i]] }'
done

# ---------------------------------------------------------------------------
step "Verify every chain with OpenSSL and with Go" \
  "openssl verify = the C library behind HAProxy/curl. x509check = Go crypto/x509 behind kube-apiserver, cert-manager, istiod."
why "two independent implementations must agree; if they do not, you find out now and not in production."
for n in "${CAS[@]}"; do
  expect_ok "openssl: $n -> root" openssl verify -CAfile "$PKI/root/root.crt" "$PKI/$n/$n.crt"
  expect_ok "go:      $n -> root" x509check -roots "$PKI/root/root.crt" "$PKI/$n/$n.crt"
done

# ---------------------------------------------------------------------------
# Throwaway leaves for the policy tests. sign ISSUER_PREFIX OUT CN EKU SANS [CA]
sign() {
  local issuer="$1" out="$WORK/$2" cn="$3" eku="$4" sans="$5" isca="${6:-}"
  openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$out.key" 2>/dev/null
  # Istio workload certs have no CN, only a URI SAN: mimic that with an O-only subject
  openssl req -new -key "$out.key" -subj "${cn:+/CN=$cn}${cn:-/O=pki-lab test}" -out "$out.csr"
  {
    if [[ -n "$isca" ]]; then echo "basicConstraints=critical,CA:true"; echo "keyUsage=critical,keyCertSign,cRLSign"
    else echo "basicConstraints=critical,CA:false"; echo "keyUsage=critical,digitalSignature"; echo "extendedKeyUsage=$eku"; fi
    [[ -n "$sans" ]] && echo "subjectAltName=$sans"
  } > "$out.ext"
  # shellcheck disable=SC2046
  openssl x509 -req -in "$out.csr" -CA "$issuer.crt" -CAkey "$issuer.key" $(passin_for "$issuer") \
    -set_serial "$(serial)" -days 1 -sha256 -extfile "$out.ext" -out "$out.crt" 2>/dev/null
}
ROOT_CRT="$PKI/root/root.crt"
# both TOOL DESC ANCHOR INTER PURPOSE LEAF: positive check with openssl and Go
ok_both() {
  local desc="$1" inter="$2" usage="$3" leaf="$4"
  expect_ok "openssl: $desc" openssl verify -CAfile "$ROOT_CRT" -untrusted "$inter" -purpose "ssl$usage" "$leaf"
  expect_ok "go:      $desc" x509check -roots "$ROOT_CRT" -inter "$inter" -usage "$usage" "$leaf"
}
# fail_both DESC INTER USAGE LEAF OPENSSL_RE GO_RE
fail_both() {
  local desc="$1" inter="$2" usage="$3" leaf="$4"
  expect_fail "openssl rejects: $desc" "$5" openssl verify -CAfile "$ROOT_CRT" -untrusted "$inter" -purpose "ssl$usage" "$leaf"
  expect_fail "go rejects:      $desc" "$6" x509check -roots "$ROOT_CRT" -inter "$inter" -usage "$usage" "$leaf"
}
NC_OSSL='permitted subtree violation|excluded subtree violation'
NC_GO='not authorized to sign for this name|not permitted|excluded'

step "Prove the name constraints with throwaway leaves" \
  "Each CA signs one name it should accept and one it must refuse. The leaves live in $WORK only."
why "a constraint you never saw fail is a constraint you only hope works."
E="$PKI/edge/edge"; K="$PKI/kubernetes/kubernetes"; M="$PKI/mesh/mesh"; I="$PKI/internal/internal"
sign "$E" edge-ok   app.pki.lab    serverAuth DNS:app.pki.lab,DNS:pt.pki.lab
sign "$E" edge-bad  www.example.com serverAuth DNS:www.example.com
sign "$E" edge-ip   app.pki.lab    serverAuth DNS:app.pki.lab,IP:192.0.2.10
ok_both   "edge   signs app.pki.lab"            "$E.crt" server "$WORK/edge-ok.crt"
fail_both "edge   signing www.example.com"      "$E.crt" server "$WORK/edge-bad.crt" "$NC_OSSL" "$NC_GO"
fail_both "edge   signing an IP SAN"            "$E.crt" server "$WORK/edge-ip.crt"  "$NC_OSSL" "$NC_GO"

sign "$K" k8s-api   kube-apiserver serverAuth \
  "DNS:kubernetes,DNS:kubernetes.default,DNS:kubernetes.default.svc,DNS:kubernetes.default.svc.cluster.local,DNS:pki-lab-control-plane,DNS:localhost,IP:10.96.0.1,IP:172.30.0.2,IP:127.0.0.1,IP:::1"
sign "$K" k8s-admin kubernetes-admin clientAuth ""
sign "$K" k8s-bad   kube-apiserver serverAuth DNS:kubernetes,DNS:api.evil.example
ok_both   "k8s    apiserver serving SANs"       "$K.crt" server "$WORK/k8s-api.crt"
ok_both   "k8s    admin client cert (no SAN)"   "$K.crt" client "$WORK/k8s-admin.crt"
fail_both "k8s    signing api.evil.example"     "$K.crt" server "$WORK/k8s-bad.crt" "$NC_OSSL" "$NC_GO"

sign "$M" mesh-ok   ""             "serverAuth,clientAuth" URI:spiffe://pki.lab/ns/app/sa/web
sign "$M" istiod    istiod         serverAuth DNS:istiod.istio-system.svc
sign "$M" mesh-bad  ""             "serverAuth,clientAuth" URI:spiffe://evil.lab/ns/app/sa/web
sign "$M" mesh-dns  ""             serverAuth DNS:web.app.svc.cluster.local
ok_both   "mesh   signs spiffe://pki.lab/..."   "$M.crt" client "$WORK/mesh-ok.crt"
ok_both   "mesh   signs istiod.istio-system.svc" "$M.crt" server "$WORK/istiod.crt"
fail_both "mesh   signing spiffe://evil.lab/..." "$M.crt" client "$WORK/mesh-bad.crt" "$NC_OSSL" "$NC_GO"
fail_both "mesh   signing a cluster.local DNS name" "$M.crt" server "$WORK/mesh-dns.crt" "$NC_OSSL" "$NC_GO"

sign "$I" int-gw    gw.pki.lab     serverAuth DNS:gw.pki.lab
sign "$I" int-lb    lb.pki.lab     clientAuth DNS:lb.pki.lab
sign "$I" int-svc   legacy         serverAuth DNS:echo.legacy.svc.cluster.local
sign "$I" int-bad   www.google.com serverAuth DNS:www.google.com
ok_both   "internal signs gw.pki.lab"           "$I.crt" server "$WORK/int-gw.crt"
ok_both   "internal signs LB client cert"       "$I.crt" client "$WORK/int-lb.crt"
ok_both   "internal signs *.svc.cluster.local"  "$I.crt" server "$WORK/int-svc.crt"
fail_both "internal signing www.google.com"     "$I.crt" server "$WORK/int-bad.crt" "$NC_OSSL" "$NC_GO"

# ---------------------------------------------------------------------------
step "Prove EKU chaining, path length and the missing intermediate" \
  "Three classic mistakes, each refused by both libraries."
why "these are the errors you will meet in the failure gallery (phase 7); here you see them on day one."
sign "$E" edge-both app.pki.lab "serverAuth,clientAuth" DNS:app.pki.lab
fail_both "edge leaf used as a CLIENT cert (edge CA allows serverAuth only)" "$E.crt" client "$WORK/edge-both.crt" \
  'unsuitable certificate purpose|unsupported certificate purpose' 'incompatible key usage'
sign "$E" subca "Rogue Sub CA" "" "" ca
sign "$WORK/subca" rogue-leaf app.pki.lab serverAuth DNS:app.pki.lab
cat "$E.crt" "$WORK/subca.crt" > "$WORK/edge+subca.pem"
fail_both "a sub-CA under edge (pathlen:0)" "$WORK/edge+subca.pem" server "$WORK/rogue-leaf.crt" \
  'path length constraint exceeded' 'too many intermediates|path length'
expect_fail "openssl rejects: leaf without its intermediate" 'unable to get local issuer certificate' \
  openssl verify -CAfile "$ROOT_CRT" "$WORK/edge-ok.crt"
expect_fail "go rejects:      leaf without its intermediate" 'unknown authority' \
  x509check -roots "$ROOT_CRT" "$WORK/edge-ok.crt"
cat "$WORK/edge-ok.crt" "$E.crt" > "$WORK/edge-full.pem"
expect_ok   "go accepts the same leaf sent as a fullchain (leaf + intermediate)" \
  x509check -roots "$ROOT_CRT" -usage server "$WORK/edge-full.pem"

# ---------------------------------------------------------------------------
step "Trust the narrowest anchor" \
  "kube-apiserver trusts the Kubernetes CA (not the root) as its client CA. Simulate that."
why "everything chains to one root, but each consumer should trust only the intermediate it needs."
expect_ok   "openssl: admin cert accepted with Kubernetes CA as the only anchor" \
  openssl verify -partial_chain -CAfile "$K.crt" -purpose sslclient "$WORK/k8s-admin.crt"
expect_ok   "go:      admin cert accepted with Kubernetes CA as the only anchor" \
  x509check -roots "$K.crt" -usage client "$WORK/k8s-admin.crt"
expect_fail "openssl rejects: a mesh cert (same root!) as an apiserver client" 'unable to get local issuer certificate' \
  openssl verify -partial_chain -CAfile "$K.crt" -untrusted "$M.crt" -purpose sslclient "$WORK/mesh-ok.crt"
expect_fail "go rejects:      a mesh cert (same root!) as an apiserver client" 'unknown authority' \
  x509check -roots "$K.crt" -inter "$M.crt" -usage client "$WORK/mesh-ok.crt"
info "${DIM}Had we given the apiserver root.crt as its client CA, the mesh cert would have been accepted.${R}"
expect_ok   "openssl: ...which is exactly what happens with root.crt as the anchor" \
  openssl verify -CAfile "$ROOT_CRT" -untrusted "$M.crt" -purpose sslclient "$WORK/mesh-ok.crt"

# ---------------------------------------------------------------------------
step "Where the keys are" \
  "Every private key, who uses it, and its file mode. Certificates are public; keys are not."
why "you cannot protect a key you cannot point to."
printf "  ${B}%-31s %-6s %-10s %s${R}\n" "file" "mode" "at rest" "used by"
for n in root "${CAS[@]}"; do
  f="$PKI/$n/$n.key"
  enc="plain"; head -1 "$f" | grep -q ENCRYPTED && enc="encrypted"
  u="${USER_OF[$n]:-you, only during this ceremony}"
  printf "  %-31s %-6s %-10s %s\n" "pki/$n/$n.key" "$(stat -c %a "$f")" "$enc" "$u"
  ok=0; [[ "$(stat -c %a "$f")" == 600 ]] && ok=1
  check "$ok" "pki/$n/$n.key is readable by its owner only (0600)"
done
info "${DIM}Passphrases: $(ls "$SECRETS" | paste -sd' ') in secrets/ (gitignored, mode 0600)${R}"

summary
