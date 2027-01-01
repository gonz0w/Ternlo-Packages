#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
# Verify both pinned inputs and the compiled artifacts before loading code.
examples/sessions/check.sh
exec elixir -pa .work/access \
  -r "$TERNLO_ROOT/compiler/ops/hosts/session_primitives.exs" \
  -r packages/sessions/session_host.exs \
  -r examples/browser_session/recipient.exs \
  -r examples/browser_session/proof.exs \
  -r examples/browser_session/offline.exs \
  examples/browser_session/offline_test.exs
