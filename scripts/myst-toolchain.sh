#!/usr/bin/env bash
# Resolves the MyST fork used to build these publications and exports MYST_CJS.
#
# Sourced by build.sh (site) and build-pdf.sh (LaTeX/PDF) so both use the same
# toolchain:
#   MYSTMD_DIR     explicit checkout; built here only when MYSTMD_MANAGED=1
#   ../mystmd      sibling checkout, used as-is when already built
#   ../../mystmd   grandparent sibling, likewise
#   ./mystmd       otherwise cloned and built here (ignored by git)
#
# Also puts bun on PATH, installing it when absent, since building the fork
# needs it.
#
# Requires PROJECT_DIR to be set by the caller.
# Env: MYSTMD_REPO, MYSTMD_BRANCH, MYSTMD_DIR, MYSTMD_MANAGED, BUN_INSTALL

MYSTMD_REPO="${MYSTMD_REPO:-https://github.com/regenscheid/mystmd.git}"
MYSTMD_BRANCH="${MYSTMD_BRANCH:-main}"

if [[ -z "${PROJECT_DIR:-}" ]]; then
  echo "myst-toolchain.sh: PROJECT_DIR is not set" >&2
  exit 1
fi

# --- bun ---------------------------------------------------------------
export BUN_INSTALL="${BUN_INSTALL:-$HOME/.bun}"
export PATH="$BUN_INSTALL/bin:$PATH"
if ! command -v bun >/dev/null 2>&1; then
  echo "Installing bun into $BUN_INSTALL"
  curl -fsSL https://bun.sh/install | bash
  export PATH="$BUN_INSTALL/bin:$PATH"
fi

# --- locate the fork ---------------------------------------------------
if [[ -n "${MYSTMD_DIR:-}" ]]; then
  TOOLCHAIN_DIR="$MYSTMD_DIR"
  if [[ "${MYSTMD_MANAGED:-0}" == "1" || ! -d "$TOOLCHAIN_DIR/.git" ]]; then
    EXTERNAL_TOOLCHAIN=0
  else
    EXTERNAL_TOOLCHAIN=1
  fi
elif [[ -f "$PROJECT_DIR/../mystmd/packages/mystmd/dist/myst.cjs" ]]; then
  TOOLCHAIN_DIR="$(cd "$PROJECT_DIR/../mystmd" && pwd)"
  EXTERNAL_TOOLCHAIN=1
elif [[ -f "$PROJECT_DIR/../../mystmd/packages/mystmd/dist/myst.cjs" ]]; then
  TOOLCHAIN_DIR="$(cd "$PROJECT_DIR/../../mystmd" && pwd)"
  EXTERNAL_TOOLCHAIN=1
else
  TOOLCHAIN_DIR="$PROJECT_DIR/mystmd"
  EXTERNAL_TOOLCHAIN=0
fi

if [[ "$EXTERNAL_TOOLCHAIN" -eq 0 ]]; then
  if [[ -d "$TOOLCHAIN_DIR/.git" ]]; then
    git -C "$TOOLCHAIN_DIR" fetch origin "$MYSTMD_BRANCH"
    git -C "$TOOLCHAIN_DIR" checkout --detach "origin/$MYSTMD_BRANCH"
  elif [[ -e "$TOOLCHAIN_DIR" ]]; then
    echo "Managed MyST directory exists but is not a Git checkout: $TOOLCHAIN_DIR" >&2
    exit 1
  else
    git clone --depth 1 --branch "$MYSTMD_BRANCH" "$MYSTMD_REPO" "$TOOLCHAIN_DIR"
  fi
  (
    cd "$TOOLCHAIN_DIR" || exit 1
    bun install
    bun run build
  ) || {
    echo "Failed to build the MyST toolchain in $TOOLCHAIN_DIR" >&2
    exit 1
  }
else
  echo "Using the MyST checkout at $TOOLCHAIN_DIR as-is"
fi

MYST_CJS="$TOOLCHAIN_DIR/packages/mystmd/dist/myst.cjs"
if [[ ! -f "$MYST_CJS" ]]; then
  echo "MyST CLI was not built at $MYST_CJS" >&2
  exit 1
fi
export MYST_CJS
