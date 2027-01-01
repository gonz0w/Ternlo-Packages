#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
: "${TERNLO_ROOT:?Set TERNLO_ROOT to the reviewed Ternlo checkout}"
binding="$TERNLO_ROOT/compiler/ops/hosts/session_primitives.exs"
# Pin the fixed host input independently of a future squash commit.
expected=a866995f748bbfd5c0a7551d4e6d1f90379b24cf064a8bdd218ab2d4be4b6a30
actual=$(shasum -a 256 "$binding")
if [ "${actual%% *}" != "$expected" ]; then
  echo 'Incompatible session host source' >&2
  exit 1
fi
cli="$TERNLO_ROOT/compiler/bin/ternlo"
"$cli" pkg verify examples/access
"$cli" verify examples/access .work/access
exec elixir -pa .work/access -r "$binding" -r examples/sessions/session_host.exs \
  -r examples/sessions/consumer.exs examples/sessions/session_test.exs
