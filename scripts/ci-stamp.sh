#!/usr/bin/env bash
# ci-stamp.sh — mark a publication's PDF as a CI build, not a release.
#
# Rewrites the `options:` block of each publication's YAML frontmatter so the
# NIST template stamps the build on the cover AND in the running header of
# every page:
#
#   internal_header_text  red text, top right of the cover
#   draft_stage           "(...)" under the cover and title-page titles
#   short_title_two       second line of the running header, every page
#   publication_month     the header date line, every page
#   publication_year
#
# This EDITS THE WORKING TREE in place and is meant for a throwaway CI
# checkout. It is idempotent: a key already present is replaced, not repeated.
# Never commit its output.
#
# Usage:
#   scripts/ci-stamp.sh [options] FILE...
#   scripts/ci-stamp.sh                     # the three PIV publications
#
#   --sha TEXT     commit to record      (default: git rev-parse --short HEAD)
#   --date TEXT    build date, ISO       (default: today, UTC)
#   --kind TEXT    build kind shown in the stage line and header (default: CI)
#   --banner TEXT  red cover text        (default: UNOFFICIAL <kind> BUILD - NOT FOR DISTRIBUTION)
#   --stage TEXT   whole stage line      (default: Working Draft - <kind> build <sha>)
#   --no-date      leave publication_month/year alone
#   -n, --dry-run  print the new frontmatter, change nothing
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

SHA=""
BUILD_DATE=""
KIND="CI"
BANNER=""
STAGE=""
SET_DATE=1
DRY_RUN=0
FILES=()

die() { echo "ci-stamp: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --sha)     [[ $# -ge 2 ]] || die "$1 needs a value"; SHA="$2"; shift 2 ;;
    --sha=*)   SHA="${1#*=}"; shift ;;
    --date)    [[ $# -ge 2 ]] || die "$1 needs a value"; BUILD_DATE="$2"; shift 2 ;;
    --date=*)  BUILD_DATE="${1#*=}"; shift ;;
    --kind)    [[ $# -ge 2 ]] || die "$1 needs a value"; KIND="$2"; shift 2 ;;
    --kind=*)  KIND="${1#*=}"; shift ;;
    --banner)  [[ $# -ge 2 ]] || die "$1 needs a value"; BANNER="$2"; shift 2 ;;
    --banner=*) BANNER="${1#*=}"; shift ;;
    --stage)   [[ $# -ge 2 ]] || die "$1 needs a value"; STAGE="$2"; shift 2 ;;
    --stage=*) STAGE="${1#*=}"; shift ;;
    --no-date) SET_DATE=0; shift ;;
    -n|--dry-run) DRY_RUN=1; shift ;;
    -h|--help) awk 'NR>1 && !/^#/{exit} NR>1{sub(/^# ?/,""); print}' "$0"; exit 0 ;;
    -*)        die "unknown option: $1" ;;
    *)         FILES+=("$1"); shift ;;
  esac
done

if [[ ${#FILES[@]} -eq 0 ]]; then
  FILES=(
    "$PROJECT_DIR/800-73pt1/SP800-73pt1.md"
    "$PROJECT_DIR/800-73pt2/SP800-73pt2.md"
    "$PROJECT_DIR/800-78/SP800-78.md"
  )
fi

# Defaults that need the repo or the clock.
if [[ -z "$SHA" ]]; then
  SHA="$(git -C "$PROJECT_DIR" rev-parse --short HEAD 2>/dev/null || echo unknown)"
fi
if [[ -z "$BUILD_DATE" ]]; then
  BUILD_DATE="$(date -u '+%Y-%m-%d')"
fi
[[ -n "$BANNER" ]] || BANNER="UNOFFICIAL ${KIND} BUILD - NOT FOR DISTRIBUTION"
[[ -n "$STAGE"  ]] || STAGE="Working Draft - ${KIND} build ${SHA}"
HEADER_LINE="${KIND} build ${SHA} - ${BUILD_DATE}"

# publication_month/year from the build date, for the running header.
PUB_YEAR="${BUILD_DATE%%-*}"
MONTH_NUM="$(printf '%s' "$BUILD_DATE" | cut -d- -f2)"
case "$MONTH_NUM" in
  01) PUB_MONTH=January ;;  02) PUB_MONTH=February ;; 03) PUB_MONTH=March ;;
  04) PUB_MONTH=April ;;    05) PUB_MONTH=May ;;      06) PUB_MONTH=June ;;
  07) PUB_MONTH=July ;;     08) PUB_MONTH=August ;;   09) PUB_MONTH=September ;;
  10) PUB_MONTH=October ;;  11) PUB_MONTH=November ;; 12) PUB_MONTH=December ;;
  *)  die "cannot read a month out of --date '$BUILD_DATE' (want YYYY-MM-DD)" ;;
esac

STAMP_KEYS=(internal_header_text draft_stage short_title_two)
STAMP_VALS=("$BANNER" "$STAGE" "$HEADER_LINE")
if [[ "$SET_DATE" -eq 1 ]]; then
  STAMP_KEYS+=(publication_month publication_year)
  STAMP_VALS+=("$PUB_MONTH" "$PUB_YEAR")
fi

# One key<TAB>value per line, in a file: awk -v mangles backslash escapes and
# the BSD awk on macOS rejects a newline inside a -v value outright.
AWK_PROG="$(mktemp)"
PAIRS_FILE="$(mktemp)"
trap 'rm -f "$AWK_PROG" "$PAIRS_FILE"' EXIT
for i in "${!STAMP_KEYS[@]}"; do
  printf '%s\t%s\n' "${STAMP_KEYS[$i]}" "${STAMP_VALS[$i]}" >> "$PAIRS_FILE"
done
cat > "$AWK_PROG" <<'AWKEOF'
# Rewrites the options: block of a MyST markdown file's YAML frontmatter.
# -v pairsfile=<path>   lines of "key<TAB>value", the keys to set
function yamlquote(s) {
  gsub(/\\/, "\\\\", s)
  gsub(/"/, "\\\"", s)
  return "\"" s "\""
}
BEGIN {
  nk = 0
  while ((getline line < pairsfile) > 0) {
    if (line == "") continue
    split(line, kv, "\t")
    nk++
    key[nk] = kv[1]
    val[nk] = kv[2]
    seen[kv[1]] = 0
  }
  close(pairsfile)
  if (nk == 0) { print "ci-stamp: no keys to stamp" > "/dev/stderr"; exit 3 }
  state = 0        # 0 before frontmatter, 1 inside, 2 after
  inopts = 0
  haveopts = 0
  out = 0
}
# --- line 1 must open the frontmatter ---
NR == 1 {
  if ($0 != "---") { print "ci-stamp: " FILENAME " does not start with ---" > "/dev/stderr"; exit 3 }
  state = 1
  print
  next
}
# --- inside the frontmatter ---
state == 1 {
  # closing fence
  if ($0 == "---") {
    if (inopts) { emit_missing(); inopts = 0 }
    if (!haveopts) {
      print "options:"
      for (i = 1; i <= nk; i++) print "  " key[i] ": " yamlquote(val[i])
      haveopts = 1
    }
    state = 2
    print
    next
  }
  # start of the options block
  if ($0 ~ /^options:[[:space:]]*$/) {
    haveopts = 1
    inopts = 1
    print
    next
  }
  if (inopts) {
    # a new top-level key ends the options block
    if ($0 ~ /^[^[:space:]#]/) {
      emit_missing()
      inopts = 0
      print
      next
    }
    # replace a key we are stamping, keeping its indent
    for (i = 1; i <= nk; i++) {
      if ($0 ~ ("^[[:space:]]+" key[i] ":")) {
        match($0, /^[[:space:]]+/)
        indent = substr($0, 1, RLENGTH)
        print indent key[i] ": " yamlquote(val[i])
        seen[key[i]] = 1
        next
      }
    }
  }
  print
  next
}
# --- body, untouched ---
{ print }
function emit_missing(   i) {
  for (i = 1; i <= nk; i++) {
    if (!seen[key[i]]) {
      print "  " key[i] ": " yamlquote(val[i])
      seen[key[i]] = 1
    }
  }
}
END {
  if (state == 0) { print "ci-stamp: " FILENAME " has no frontmatter" > "/dev/stderr"; exit 3 }
  if (state == 1) { print "ci-stamp: " FILENAME " frontmatter is not closed" > "/dev/stderr"; exit 3 }
}
AWKEOF

echo "ci-stamp: ${KIND} build ${SHA} (${BUILD_DATE})"
for f in "${FILES[@]}"; do
  [[ -f "$f" ]] || die "no such file: $f"
  tmp="$(mktemp)"
  awk -v pairsfile="$PAIRS_FILE" -f "$AWK_PROG" "$f" > "$tmp"
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "--- $f (dry run) ---"
    awk '/^---$/{n++; if (n==2) {print; exit}} {print}' "$tmp"
    rm -f "$tmp"
  else
    mv "$tmp" "$f"
    echo "  stamped $f"
  fi
done
