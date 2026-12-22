#!/usr/bin/env bash
# Builds the publication PDFs.
#
# The LaTeX export is produced by the MyST fork; each PDF is compiled in the
# pinned TeX Live container (ghcr.io/regenscheid/texlive-slim), whose
# `texbuild` installs the TeX packages the template needs — the manifest that
# ships with the template first, then anything else it finds in the error log.
#
# Every publication exports into its own directory under _build/pdf, because
# Part 1 and Part 2 both carry figures named media/image9.svg, media/image10.svg
# and so on: a shared export directory would have them overwrite each other.
#
# Falls back to a local latexmk only when Docker is unavailable. Note that the
# template needs a LaTeX kernel from 2025 or later: older kernels reject
# \tagpdfsetup{float/here} and tag floats at the end of the document.
#
# Usage:
#   ./build-pdf.sh                        # all three publications
#   ./build-pdf.sh 800-78/SP800-78.md     # just one
#
# Env: TEX_IMAGE, MYST_STRICT=1, plus the MYSTMD_* variables of
#      scripts/myst-toolchain.sh
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEX_IMAGE="${TEX_IMAGE:-ghcr.io/regenscheid/texlive-slim:latest}"

# shellcheck source=scripts/myst-toolchain.sh
source "$PROJECT_DIR/scripts/myst-toolchain.sh"

cd "$PROJECT_DIR"

# The numbering plugins import unist-util-visit; without it they fail to load
# and the appendix/nonumber markers leak into the document, shifting every
# section and appendix number.
if [[ ! -d "$PROJECT_DIR/node_modules/unist-util-visit" ]]; then
  npm ci
fi

# Compile only what this run exported. A filtered run must not recompile the
# .tex files an earlier run left behind in _build/pdf, so mark the start and
# take what is newer: --force rewrites every export it targets, which makes
# that set exactly this run's output.
EXPORT_MARKER="$(mktemp)"
trap 'rm -f "$EXPORT_MARKER"' EXIT

# mystmd converts SVG figures to PDF with Inkscape. Without it they stay SVG
# and any publication with an SVG figure fails to compile, so say so up front.
if ! command -v inkscape >/dev/null 2>&1; then
  echo "Warning: Inkscape not found; SVG figures cannot be converted and the" >&2
  echo "publications that use them will fail to compile." >&2
fi

TEX_ARGS=(build --tex --force)
[[ "${MYST_STRICT:-0}" == "1" ]] && TEX_ARGS+=(--strict)
node "$MYST_CJS" "${TEX_ARGS[@]}" "$@"

TEX_FILES=()
TEX_COUNT=0
while IFS= read -r line; do
  TEX_FILES+=("$line")
  TEX_COUNT=$((TEX_COUNT + 1))
done < <(find "$PROJECT_DIR/_build/pdf" -mindepth 1 -name '*.tex' -newer "$EXPORT_MARKER" | sort)
if [[ "$TEX_COUNT" -eq 0 ]]; then
  if [[ $# -gt 0 ]]; then
    echo "This run exported no LaTeX under _build/pdf for: $*" >&2
  else
    echo "No LaTeX export was produced under _build/pdf" >&2
  fi
  exit 1
fi

if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  COMPILE=docker
  echo "Compiling $TEX_COUNT document(s) in $TEX_IMAGE"
elif command -v latexmk >/dev/null 2>&1; then
  COMPILE=latexmk
  echo "Docker unavailable; compiling with the local TeX installation"
else
  echo "Neither Docker nor latexmk is available to compile the LaTeX exports" >&2
  exit 1
fi

FAILED=""
for tex in "${TEX_FILES[@]}"; do
  dir="$(dirname "$tex")"
  name="$(basename "$tex")"
  echo "=== $name ==="
  if [[ "$COMPILE" == docker ]]; then
    # texbuild installs TeX packages with tlmgr, which needs root inside the
    # container; the files it writes land in _build/pdf, which git ignores.
    docker run --rm \
      -v "$dir":/workdir -w /workdir \
      "$TEX_IMAGE" texbuild "$name" || FAILED="$FAILED $name"
  else
    ( cd "$dir" && latexmk -lualatex -interaction=nonstopmode -file-line-error "$name" ) || FAILED="$FAILED $name"
  fi
  # A failed build can leave a partial PDF from an earlier pass; remove it so
  # it is neither mistaken for a good one nor linked from the site.
  if [[ " $FAILED " == *" $name "* ]]; then
    rm -f "${tex%.tex}.pdf"
    # texbuild prints only the last lines of latexmk's output, which can miss
    # the error that stopped LaTeX; show the error lines from the log.
    log="${tex%.tex}.log"
    if [[ -f "$log" ]]; then
      echo "---- LaTeX errors in $log ----"
      awk '/^! |^[^ ]+:[0-9]+: /{n=8} n-- > 0' "$log" | head -80
    fi
  fi
done

echo
for tex in "${TEX_FILES[@]}"; do
  pdf="${tex%.tex}.pdf"
  if [[ -f "$pdf" ]]; then
    printf 'PDF: %s (%s)\n' "$pdf" "$(du -h "$pdf" | cut -f1 | tr -d ' ')"
  else
    printf 'MISSING: %s\n' "$pdf"
  fi
done

if [[ -n "$FAILED" ]]; then
  echo >&2
  echo "Failed to compile:$FAILED" >&2
  exit 1
fi
