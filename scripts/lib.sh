# Shared helpers for the pki-lab scripts. Source it: . "$(dirname "$0")/lib.sh"
#
# Style (same as the Keycloak POC): numbered steps, a "Why:" line per step,
# PASS/FAIL checks, a total at the end and a non-zero exit when a check failed.
#   AUTO=1   run straight through, no "press Enter" pauses

LAB_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AUTO="${AUTO:-0}"
export PATH="$LAB_ROOT/bin:$PATH"

if [[ -t 1 ]]; then
  B=$'\e[1m'; DIM=$'\e[2m'; R=$'\e[0m'
  RED=$'\e[31m'; GREEN=$'\e[32m'; YELLOW=$'\e[33m'; BLUE=$'\e[34m'; MAGENTA=$'\e[35m'; CYAN=$'\e[36m'
else
  B=; DIM=; R=; RED=; GREEN=; YELLOW=; BLUE=; MAGENTA=; CYAN=
fi

PASSED=0
FAILED=0
STEPS=0

pause() {
  if [[ "$AUTO" != "1" && -t 0 ]]; then
    read -r -p "  ${DIM}${1:-press Enter to run}${R} " _
  fi
}
# step TITLE [LINE...]: start a numbered step
step() {
  if (( STEPS > 0 )); then pause "press Enter for the next step"; fi
  STEPS=$((STEPS + 1))
  echo
  echo "${B}${CYAN}━━━ ${STEPS}. $1 ━━━${R}"
  shift
  for line in "$@"; do echo "  $line"; done
}
why() { echo "${MAGENTA}${B}Why:${R}${MAGENTA} $1${R}"; }
info() { echo "  $1"; }
show_cmd() { echo "  ${YELLOW}\$ $1${R}"; }
die() { echo "${RED}${B}ERROR:${R}${RED} $1${R}" >&2; exit 2; }

# check OK DESCRIPTION: OK is 1 or 0
check() {
  if [[ "$1" == 1 ]]; then
    echo "  ${GREEN}✔ PASS${R} $2"; PASSED=$((PASSED + 1))
  else
    echo "  ${RED}✘ FAIL $2${R}"; FAILED=$((FAILED + 1))
  fi
}

# expect_ok DESCRIPTION CMD...: PASS when CMD exits 0
expect_ok() {
  local desc="$1" out; shift
  if out="$("$@" 2>&1)"; then
    check 1 "$desc"
  else
    check 0 "$desc"
    echo "$out" | sed "s/^/      ${DIM}/;s/\$/${R}/"
  fi
}

# expect_fail DESCRIPTION REGEX CMD...: PASS when CMD fails AND its output matches REGEX.
# The exact error is printed, because the error text is the lesson.
expect_fail() {
  local desc="$1" re="$2" out rc; shift 2
  out="$("$@" 2>&1)"; rc=$?
  if (( rc != 0 )) && grep -qE "$re" <<<"$out"; then
    check 1 "$desc"
    grep -E "$re" <<<"$out" | head -2 | sed "s/^FAIL //;s/^/      ${YELLOW}→ /;s/\$/${R}/"
  else
    check 0 "$desc (exit $rc, expected an error matching /$re/)"
    echo "$out" | head -5 | sed "s/^/      ${DIM}/;s/\$/${R}/"
  fi
}

summary() {
  echo
  if (( FAILED == 0 )); then
    echo "${GREEN}${B}All $PASSED checks passed.${R}"
  else
    echo "${RED}${B}$FAILED of $((PASSED + FAILED)) checks FAILED.${R}"
  fi
  (( FAILED == 0 ))
}
