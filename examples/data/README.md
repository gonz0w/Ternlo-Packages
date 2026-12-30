# Scoped PostgreSQL queries

This synthetic host example runs the pinned Ternlo SQL checker and BEAM
pool from Elixir. It exercises internal development interfaces only.
No Web framework, public service or cursor pagination is involved.

Use the [isolated compiler setup](../../CONTRIBUTING.md#run-the-validation-example)
at Ternlo 24079bbf56c95be938c57486985f6b6325459725. The development
environment is macOS 27.3 arm64, Elixir 1.20.4, OTP 29, Python 3.14.7
and PostgreSQL 18.6. From the repository root, check signatures offline.

```sh
script="$PWD/tools/check_data.exs"
(cd .work/ternlo/compiler && mix run --no-compile --no-start "$script")
```

With explicit cluster creation and cleanup authority, follow the
[disposable migration procedure](../migrations/README.md) and run
`python3 -B tools/check_migrations.py --queries`. The runner creates
[synthetic tables](setup.sql) and a limited ternlo_app login in its
private cluster, checks readiness and runs [the tests](../../tools/check_data.exs).
It stops and removes that cluster on normal completion. Never run setup
against a shared instance.

[The host](data.exs) authorizes only site 1 and channel 2. It gives the
reader a slug lookup and the writer a submission and lookup plan.
The host is trusted to select the operation, grant and scope. The SQL
login alone does not enforce tenant isolation. A missing article yields
an empty list. A visible row can have a null summary.

Keep the submission ID stable within the authorized scope. A duplicate
inside a transaction must match the original body or return a conflict.
After an unknown commit outcome, obtain a lookup-only receipt grant with a fresh deadline and
look up that same key before any retry. A matching body confirms the
submission. An absent row or failed read leaves the outcome unresolved.
The fixture models a lost acknowledgement after a real commit, without
injecting a network fault. It also checks rollback, expired deadlines
and reuse of a one-connection pool.
