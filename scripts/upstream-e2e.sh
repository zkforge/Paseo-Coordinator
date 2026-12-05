#!/usr/bin/env bash
# Run the coordinator end-to-end tests inside an unmodified checkout of upstream Paseo.
#
# The tests drive a real in-process Paseo daemon (and, with --browser, the Expo web app), so they
# need Paseo's own test harness. This script clones getpaseo/paseo at PASEO_REF, drops this plugin
# into plugins/coordinator and the specs next to Paseo's own, then runs them. Nothing in Paseo is
# patched.
#
#   scripts/upstream-e2e.sh             # server end-to-end tests (fake agents, scripted model)
#   scripts/upstream-e2e.sh --browser   # also the Playwright browser spec
#
# Env: PASEO_REF (default: the commit CI pins), PASEO_DIR (default: .upstream/paseo)
set -euo pipefail

PLUGIN_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASEO_REF="${PASEO_REF:-$(cat "$PLUGIN_ROOT/scripts/paseo-ref")}"
PASEO_DIR="${PASEO_DIR:-$PLUGIN_ROOT/.upstream/paseo}"
BROWSER=0
[[ "${1:-}" == "--browser" ]] && BROWSER=1

if [[ ! -e "$PASEO_DIR/.git" ]]; then
  git clone --filter=blob:none https://github.com/getpaseo/paseo "$PASEO_DIR"
fi
git -C "$PASEO_DIR" fetch --quiet origin "$PASEO_REF"
git -C "$PASEO_DIR" checkout --quiet --force FETCH_HEAD
git -C "$PASEO_DIR" clean -fdq plugins/coordinator
echo "Paseo at $(git -C "$PASEO_DIR" log -1 --format='%h %s')"

# Install the plugin the way a user would see it: its files, no node_modules, no tests.
mkdir -p "$PASEO_DIR/plugins/coordinator"
tar -C "$PLUGIN_ROOT" -cf - \
  --exclude=./node_modules --exclude=./.git --exclude=./.upstream --exclude=./e2e . |
  tar -C "$PASEO_DIR/plugins/coordinator" -xf -
cp "$PLUGIN_ROOT/e2e/server/coordinator.e2e.test.ts" "$PASEO_DIR/packages/server/src/server/plugins/"
cp "$PLUGIN_ROOT/e2e/browser/plugin-coordinator.spec.ts" "$PASEO_DIR/packages/app/e2e/browser/"

cd "$PASEO_DIR"
if [[ ! -d node_modules ]]; then
  npm ci --ignore-scripts --no-audit --no-fund
  PATH="$PWD/node_modules/.bin:$PATH" node scripts/postinstall-patches.mjs
fi
npm run build:server-deps

(cd packages/server && npx vitest run src/server/plugins/coordinator.e2e.test.ts --maxWorkers=1)

if [[ "$BROWSER" == 1 ]]; then
  npm run build:server
  (cd packages/app && npx playwright test e2e/browser/plugin-coordinator.spec.ts --trace off)
fi
