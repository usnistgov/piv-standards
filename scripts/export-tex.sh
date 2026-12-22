#!/usr/bin/env bash
# Exports the LaTeX for the given publications (default: every publication with
# a tex export) into _build/pdf, ready to compile.
#
# Used by build-pdf.sh and by both CI pipelines. Beyond `myst build --tex`, it:
#
# - downloads each LaTeX template once before exporting. The exports run in
#   parallel, and when the template is not cached yet each one downloads and
#   unpacks it into the same folder at the same time, so one can read a
#   half-written copy and fail ("unexpected end of file");
# - where flock is available (Linux, so CI), runs Inkscape through
#   scripts/ci-bin/inkscape, which converts one SVG at a time and retries a
#   failure once. Concurrent Inkscape instances have crashed on CI runners
#   (Gio::DBus::Error), leaving the figure as a lower-resolution PNG;
# - deletes the selected publications' .tex first, so a .tex that exists
#   afterwards was written by this run, and lists the .tex files it should
#   have produced in _build/pdf/expected-exports.txt. mystmd can fail one
#   export and still exit 0, so the compile step checks that list.
#
# Usage: scripts/export-tex.sh [publication.md ...]
# Env:   MYST_STRICT=1, plus the MYSTMD_* variables of scripts/myst-toolchain.sh
set -euo pipefail

PROJECT_DIR="${PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
# shellcheck source=scripts/myst-toolchain.sh
source "$PROJECT_DIR/scripts/myst-toolchain.sh"
cd "$PROJECT_DIR"

FILES=("$@")
if [[ ${#FILES[@]} -eq 0 ]]; then
  while IFS= read -r f; do FILES+=("$f"); done < <(grep -lE '^ *- format: tex' -- */*.md | sort)
fi
if [[ ${#FILES[@]} -eq 0 ]]; then
  echo "No publication declares a tex export" >&2
  exit 1
fi

EXPECTED=()
TEMPLATES=()
for f in "${FILES[@]}"; do
  while IFS= read -r t; do EXPECTED+=("$t"); done < <(grep -oE '_build/pdf/[^ ]+\.tex' "$f" || true)
  while IFS= read -r t; do TEMPLATES+=("$t"); done < <(grep -oE '^ *template: [^ ]+' "$f" | awk '{print $2}' || true)
done

mkdir -p _build/pdf
for t in ${EXPECTED[@]+"${EXPECTED[@]}"}; do rm -f "$t"; done
printf '%s\n' ${EXPECTED[@]+"${EXPECTED[@]}"} > _build/pdf/expected-exports.txt

for t in $(printf '%s\n' ${TEMPLATES[@]+"${TEMPLATES[@]}"} | sort -u); do
  node "$MYST_CJS" templates download --tex --force "$t"
done

if command -v inkscape >/dev/null 2>&1; then
  if command -v flock >/dev/null 2>&1; then
    INKSCAPE_BIN="$(command -v inkscape)"
    export INKSCAPE_BIN
    export PATH="$PROJECT_DIR/scripts/ci-bin:$PATH"
  fi
else
  echo "Warning: Inkscape not found; SVG figures cannot be converted and the" >&2
  echo "publications that use them will fail to compile." >&2
fi

TEX_ARGS=(build --tex --force)
[[ "${MYST_STRICT:-0}" == "1" ]] && TEX_ARGS+=(--strict)
node "$MYST_CJS" "${TEX_ARGS[@]}" "${FILES[@]}"

MISSING=0
for t in ${EXPECTED[@]+"${EXPECTED[@]}"}; do
  if [[ ! -f "$t" ]]; then
    echo "ERROR: the LaTeX export did not produce $t" >&2
    MISSING=1
  fi
done
[[ "$MISSING" -eq 0 ]] && echo "Exported: ${EXPECTED[*]-}"
exit 0
