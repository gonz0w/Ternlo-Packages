# Contributing to Ternlo-Packages

Start with [project policy](PROJECT.md). Work from a clean branch.
Keep examples fictional and label proposed interfaces clearly.

## Run the validation example

The offline check covers this local configuration only.

| Ternlo | OTP | Elixir and Mix | Host |
| --- | --- | --- | --- |
| 0.1.0-dev [24079bb](https://github.com/gonz0w/Ternlo/commit/24079bbf56c95be938c57486985f6b6325459725) | 29.0.5 | 1.20.4 | macOS 27.3 arm64 |


This is a development fixture. Use Python 3.10+ and a dedicated compiler
copy. With storage and network approval, prepare the toolchain once
from the repository root. Check free space and the [storage limits](PROJECT.md#method-and-storage) first.

```sh
df -h .
git clone --depth 1 --filter=blob:none --sparse --revision=24079bbf56c95be938c57486985f6b6325459725 https://github.com/gonz0w/Ternlo.git .work/ternlo
git -C .work/ternlo sparse-checkout set compiler/lib compiler/bin compiler/priv compiler/src
export PATH="$PWD/.work/ternlo/compiler/bin:$PATH"
ternlo pkg review .
```

Use a Git version with `clone --revision` support. In a new shell repeat
the PATH export. Inspect both manifests, sources, the check script and
`ternlo.lock` against trusted inputs. Expect just the CLI and its one
workspace member, empty capabilities and only `std.assert` and `std.text` in standard
imports. Compare the digest with an independently reviewed value.
After review, substitute that digest in this one-time local step.

```sh
ternlo pkg approve . REVIEWED_SHA256
```

Keep `ternlo.approved` local. For ordinary offline checks, run

```sh
ternlo format --check .
ternlo check .
python3 -B tools/check_validation.py
```

The script verifies the isolated consumer, runs five tests, builds and
verifies six artifacts, then calls the CLI on stock OTP. Expect page 1
to pass, page 0 to fail validation and a changed package to fail lock
verification. The script checks both manifests against the exact local
dependency and zero grant budget. It rejects an unused output allowance,
a mismatched receipt, an unrequested workspace member, a requested output
capability and incompatible validation 0.3.0. It restores the copied inputs
after each change and verifies the original workspace again.
Only the two manifests, two source files, lock and local approval are
copied. Linked inputs and fixtures over 1 MiB are rejected before copying.
It reserves 16 MiB under the project ceiling and retains up to two
`.work/validation-*` directories for review. Review holds and obtain
cleanup authority before removing disposable outputs.

On unexpected drift, stop and inspect the diff. Restore the prior reviewed
sources, manifests, lock and matching local receipt together. For intentional
changes, run `ternlo pkg resolve .`, inspect the new diff and repeat review
before approving the new digest. Ordinary checks never resolve or approve.

## Documentation and delivery checks

From the repository root with Git, Python 3.10+ and shasum available, run

```sh
python3 -B tools/check_docs.py
(cd .agent-temper && shasum -a 256 -c SHA256SUMS)
git diff --check HEAD
git status --short
```

For the initial commit use git diff --cached --check. Inspect the entire staged
file list, public links, license notices and diff for confidential material.
The checker verifies local Markdown file targets and bundle identity. Review
heading anchors, remote destinations and examples separately. Run on the exact
candidate and record the revision, outcomes and limits.

For behavior changes first specify passing and rejected cases. Keep reproduction,
build, focused tests and affected integration checks current in this guide. Pin dependencies with source, license, review,
maintenance and removal rationale. Check isolated consumers, denied grants, incompatible versions and lock drift. Run database
checks only on isolated disposable instances with explicit cleanup authority.
Missing required evidence blocks the affected acceptance.

Link the issue and describe scope, exclusions, checks and rollback in the PR.
Use GitHub closing keywords only for fully satisfied implementation work.
After independent review and integration reconcile issue states and blockers.
See [security guidance](SECURITY.md) before posting logs or examples.

## PostgreSQL examples

Run the [offline checked SQL probe](docs/CAPABILITIES.md#checked-postgresql-plans)
for query changes. For the [migration fixture](examples/migrations/README.md)
run `python3 -B tools/check_migrations.py` with explicit disposable cluster
and cleanup authority. Expect role denial, interrupted upgrade recovery,
repeatable migration, drift rejection and successful cleanup. Do not use
an existing server.

For [scoped queries](examples/data/README.md), check signatures offline
and use `python3 -B tools/check_migrations.py --queries` with the same
explicit cleanup authority. Require schema readiness and successful
scope, null, rollback, duplicate, conflict, timeout and pool checks.
The same run checks fixed snapshot pages, including tied timestamps,
lookahead continuity and stale cursor rejection. See the [snapshot limits](examples/data/README.md#checked-snapshot-traversal).
Run `elixir tools/check_pages.exs` separately for offline page boundary,
ordering, scope and malformed window checks. No database is needed for these.

## Quota example

Use the same pinned compiler and lock review procedure as validation,
with `examples/limits` as the project path. Review the source and lock
before supplying the digest. Expect only the limits member and its
consumer, with no grants. Check free space and reserve 1 MiB for
the dedicated build under the workspace ceiling.

```sh
ternlo pkg review examples/limits
ternlo pkg approve examples/limits REVIEWED_SHA256
```

Routine checks use the existing local approval.

```sh
ternlo format --check examples/limits
ternlo check examples/limits
ternlo test examples/limits
ternlo build --out .work/limits examples/limits
ternlo verify examples/limits .work/limits
elixir -pa .work/limits examples/limits/check.exs
```

Expect two tests and three admissions out of twelve concurrent attempts.
The [example store](examples/limits/check.exs) uses synthetic values only.

## Audit example

Follow the [validation setup](#run-the-validation-example) and review
`examples/audit` independently. Expect only audit and its consumer with
no capabilities or quota storage. After inspecting the sources and lock,
approve the reviewed digest locally once.

```sh
ternlo pkg review examples/audit
ternlo pkg approve examples/audit REVIEWED_SHA256
```

Reserve 1 MiB for the dedicated build within the project ceiling.
Routine checks should pass three tests and verify six artifacts.

```sh
ternlo format --check examples/audit
ternlo check examples/audit
ternlo test examples/audit
ternlo build --out .work/audit examples/audit
ternlo verify examples/audit .work/audit
```

## Permissions example

Use the [pinned toolchain](#run-the-validation-example) and reserve 1 MiB
under the workspace ceiling. Inspect both manifests, source and lock with
`ternlo pkg review examples/permissions`. Expect only the consumer and
permissions, with no grants. After review, run
`ternlo pkg approve examples/permissions REVIEWED_SHA256` once locally.

```sh
ternlo format --check examples/permissions
ternlo check examples/permissions
ternlo test examples/permissions
ternlo build --out .work/permissions examples/permissions
ternlo verify examples/permissions .work/permissions
```

Expect two tests and six verified artifacts. Restore the prior reviewed
inputs and matching receipt together if verification fails.

## Synchronous mail example

Use the [pinned toolchain](#run-the-validation-example) and reserve 1 MiB
under the workspace ceiling. Inspect both manifests, source and lock with
`ternlo pkg review examples/mail`. Expect only the consumer and
mail, with no grants. After review, run
`ternlo pkg approve examples/mail REVIEWED_SHA256` once locally.

```sh
ternlo format --check examples/mail
ternlo check examples/mail
ternlo test examples/mail
ternlo build --out .work/mail examples/mail
ternlo verify examples/mail .work/mail
```

Expect two tests and six verified artifacts. Restore the prior reviewed
inputs and matching receipt together if verification fails.

## Optional outbox check

With the [mail build](#synchronous-mail-example) verified and explicit
permission for the [disposable cluster](examples/migrations/README.md),
including restart and cleanup, run

```sh
ternlo verify examples/mail .work/mail && python3 -B tools/check_migrations.py --outbox
```

Expect the migration checks plus commit and rollback across a restart,
a temporary refusal then local acceptance, duplicate suppression, stale
completion denial, expiry, retry exhaustion and an unknown outcome hold.
The default migration command does not require mail or start this scenario.

## Rehearse an independent upgrade

Use a full local Git history and the pinned compiler above. Keep the
reviewed receipts for the root validation 0.2.0 and limits 0.1.0 examples.
Reserve 8 MiB per rehearsal under the project ceiling. Prepare the historic
CLI once, inspect the extracted source and manifests against e674730,
and check the original digest in the review evidence for issue 2.

```sh
python3 -B tools/check_upgrades.py --prepare
ternlo pkg review .work/validation-baseline
ternlo pkg approve .work/validation-baseline REVIEWED_SHA256
```

Review the three Git snapshots named in [the runner](tools/check_upgrades.py),
including the limits adapter outside its lock. Run
`python3 -B tools/check_upgrades.py` without the preparation flag for normal
checks. Five fresh directories exercise the original CLI, quota service,
upgraded CLI, restored CLI and unchanged service. The runner also checks
that an old exact requirement rejects the new member. It retains up to
two rehearsal directories for review. Obtain cleanup authority before
retiring them. Missing history or approvals require reviewed inputs.
Do not approve a new digest merely to pass the rehearsal.

## Candidate verification

Run the [offline rehearsal](docs/MAINTENANCE.md#local-rehearsal) after preparing the five preview builds.

## Access decisions

Use the [pinned toolchain](#run-the-validation-example) and reserve 1 MiB
under the workspace ceiling. Inspect the [fixture](examples/access/README.md),
manifests, sources and lock. Expect only the access consumer and two local
libraries, identity and freshness, with no grants. Review the digest before
approving locally once.

```sh
ternlo pkg review examples/access
ternlo pkg approve examples/access REVIEWED_SHA256
```

For routine verification expect seven tests and eight verified artifacts.
The provider cases check typed failure outcomes and reject mismatched,
inactive and expired evidence before the record check.

```sh
ternlo pkg verify examples/access
ternlo format --check examples/access
ternlo check examples/access
ternlo test examples/access
ternlo build --out .work/access examples/access
ternlo verify examples/access .work/access
```

In a separate fresh copy under the same budget, include the local receipt
and run package verification against the copy. Change one input at a time.
Request identity 0.2.0 in the consumer, request output in identity, then
change the freshness source. Expect K1101 for unsatisfied dependency,
capability denial and lock mismatch respectively. Restore each input
before the next case and verify the restored copy. Never approve drift.

## Browser-free session example

Use [the sessions guide](examples/sessions/README.md) for the paired
development candidate. Its tested compiler revision differs from the
default pin above. Keep the existing access fixture and review its lock
independently. Never approve a digest supplied by a runner.

For the [offline browser-session experiment](examples/browser_session/README.md),
use the same reviewed build and run `examples/browser_session/check.sh`.
It runs the session checks first, then exercises request presentation,
form expiry, atomic writes and receipt recovery on memory and private ETS.
