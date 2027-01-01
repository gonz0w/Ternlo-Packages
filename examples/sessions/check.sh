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
lock=$(shasum -a 256 examples/access/ternlo.lock)
if [ "${lock%% *}" != "36c5eead0c975c82de7deaa00409f7a6387fdf2af9bb134db4b2a1157f69c99c" ]; then
  echo 'Unexpected access lock for the accepted development pin' >&2
  exit 1
fi
cli="$TERNLO_ROOT/compiler/bin/ternlo"
"$cli" pkg verify examples/access
"$cli" verify examples/access .work/access
adapter=packages/sessions/session_host.exs
# A separate VM proves the public interface works without example helpers.
elixir -pa .work/access -r "$binding" -r "$adapter" packages/sessions/test/consumer_test.exs
exec elixir -pa .work/access -r "$binding" -r "$adapter" -r examples/sessions/fixture.exs \
  -r examples/sessions/consumer.exs examples/sessions/session_test.exs
