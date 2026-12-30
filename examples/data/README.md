# Scoped PostgreSQL queries

This synthetic host example runs the pinned Ternlo SQL checker and BEAM
pool from Elixir. It exercises internal development interfaces only.
No Web framework, public service or paginated query is involved.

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

## Bounded page consumer

Run `elixir tools/check_pages.exs` from the repository root. The
[consumer](page.exs) takes a trusted host scope, an internal position
or nil, a page size of 1–99 and a synthetic window of
`{site, channel, posted, id}` rows. Use integer ticks and unique IDs.
The host must authorize the scope independently on every call.
A position is neither a credential nor an external cursor encoding.

The source must supply up to size plus one rows in descending order by
posting tick and then ID, strictly after the previous position. The
consumer validates even the extra row. With lookahead, it returns the
position of the last delivered row so the extra row starts the next page.
A shorter window signals the end. Only a complete source window can
establish that no rows are missing.

These tests use fixed snapshots. They do not implement a SQL continuation,
read an entire table or guarantee consistency across concurrent mutations.
The [checked SQL limitation](../../docs/CAPABILITIES.md#checked-postgresql-plans)
still applies.
