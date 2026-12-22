#!/usr/bin/env bash
# Builds the static site into _build/html.
#
# The publications each link their PDF as a download (`downloads: [{id: pdf}]`),
# and the home page links all three. The PDFs are optional: without them the
# site still builds, just without the download links. Run ./build-pdf.sh first
# to include them.
#
# Each PDF is published at a stable URL at the site root, named as exported
# (e.g. /Draft-SP.800-73pt2-6.pdf), rather than under the content-hashed name
# mystmd gives it; see scripts/stable-pdf-links.mjs.
#
# Env: BASE_URL (subpath deployments, e.g. "/piv-standards"), plus the
#      MYSTMD_* variables of scripts/myst-toolchain.sh
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE_URL="${BASE_URL:-}"

# shellcheck source=scripts/myst-toolchain.sh
source "$PROJECT_DIR/scripts/myst-toolchain.sh"

cd "$PROJECT_DIR"

if ! compgen -G "$PROJECT_DIR/_build/pdf/*/*.pdf" >/dev/null; then
  echo "Note: no PDF under _build/pdf; building the site without the download links." >&2
fi

# The numbering plugins import unist-util-visit; without it they fail to load
# and the appendix/nonumber markers leak into the document.
npm ci

# Clear cached templates to pick up any template changes.
rm -rf "$PROJECT_DIR/_build/templates"

export BASE_URL
HOST=0.0.0.0 node "$MYST_CJS" start --headless --keep-host &
MYST_PID=$!

cleanup() {
  kill "$MYST_PID" 2>/dev/null || true
  pkill -P "$MYST_PID" 2>/dev/null || true
  wait "$MYST_PID" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

for _ in $(seq 1 30); do
  if curl --fail --silent --output /dev/null http://127.0.0.1:3100; then
    break
  fi
  sleep 1
done

if ! kill -0 "$MYST_PID" 2>/dev/null; then
  echo "MyST content server exited before the static build started." >&2
  exit 1
fi

echo "=== Starting HTML build ==="
CONTENT_CDN=http://127.0.0.1:3100 \
HOST=127.0.0.1 \
node "$MYST_CJS" build --html
node "$PROJECT_DIR/scripts/stable-pdf-links.mjs" "$PROJECT_DIR/_build/html" "$PROJECT_DIR/_build/pdf"
echo "=== HTML build complete ==="
