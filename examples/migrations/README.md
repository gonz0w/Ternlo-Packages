# Explicit PostgreSQL migration fixture

This example owns a fictional schema. Keep its SQL outside application startup.
Run [the disposable test](../../tools/check_migrations.py) from the repository
root with Python 3.10+ and PostgreSQL 18.6 tools on PATH. Use an unprivileged
local account with permission to create and remove this test cluster.

```sh
python3 -B tools/check_migrations.py
```

The test reserves 128 MiB under the workspace ceiling. It creates a fresh
private directory and uses a Unix socket inside it with TCP disabled.
Local trust and unsynced initialization are only for this disposable fixture.
Do not share the account, socket or directory. The runner ignores inherited
PostgreSQL connection settings and never starts or stops an existing server.
On normal completion it stops the owned server and removes the fixture.
If shutdown fails, preserve the directory and confirm process ownership and
shutdown before any approved cleanup. Never reuse its data for a real service.

## Roles and commands

The runner bootstraps two login roles and an empty schema as a separate
fixture administrator. The operator runs [migrate.sql](migrate.sql) through
psql with ON_ERROR_STOP and target 1 or 2 as `fixture_migrator`, the schema
owner. It serializes upgrades with a transaction advisory lock. Version 1
creates the revision marker and items table. Version 2 adds a nullable note.
Repeating the current target checks the result. Downgrades are rejected.

The application role `fixture_app` needs only schema usage and SELECT.
Run [inspect.sql](inspect.sql) separately as that role with ON_ERROR_STOP
and the expected target. Require exit status zero and `schema-ready`.
It checks the revision, item columns, nullability, primary key and selected
privileges. It never repairs drift. These checks cover this fixture only.

## Recovery

A disconnected transaction before commit leaves the prior revision intact.
Inspect before retrying, including after a lost commit response. If the
target is ready, stop. If the prior version is intact, rerun the explicit
upgrade. On mismatch keep the application unavailable, compare catalog
state and data with the reviewed schema, and apply a reviewed forward repair
or restore a verified backup. Never force the marker forward. The test
restores a dropped NOT NULL constraint on known non-null synthetic rows.
It does not exercise backup recovery or crash durability.
