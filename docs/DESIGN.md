# Library design

## First consumer

The [root CLI](../ternlo.json) pins the local [validation
member](../packages/validation/ternlo.json) at 0.2.0. Each owns its own SemVer
version. This repository maintains the library. The CLI owns the field name,
the example values and how to handle an error. Neither requests any capability.
Both import the compiler's standard assertions for tests.

Import `packages.validation` and call the pure function
`positive(path: String, value: Int) -> Result<Int, (String, String)>`.
Positive integers return unchanged in `Ok`. Zero and negative integers
return `Err((path, "positive"))`. The path is a caller-supplied field label.
Use a stable label free of private data. The library does no parsing,
translation or rendering.

### Composing validation rules

All rules take a field path first and preserve the input on success.
Failures contain only the path and a stable code. Use a literal or
schema-defined path. Never put the field value in the path.

| Call after importing `packages.validation` | Rejection |
| --- | --- |
| `validation.required(path, value)` | `required` for an empty string. Whitespace counts as present. |
| `validation.max_bytes(path, value, limit)` | `max_bytes` above the inclusive UTF-8 byte limit. |
| `validation.max_scalars(path, value, limit)` | `max_scalars` above the inclusive Unicode scalar limit. |
| `validation.in_range(path, value, low, high)` | `range` for integers outside the inclusive interval. |

Negative length limits return `invalid_limit`. Reversed bounds return
`invalid_range`. Use `?` in a fallible function to compose checks and
propagate the first error, as in
[`required_text(path, value, bytes, scalars)`](../packages/validation/src/validation.ternlo).
It checks presence, bytes and scalars in that order. Bound bytes before
scalar counting to limit work. The string `猫é` uses five bytes and two
scalars. An e followed by a combining acute accent uses two scalars.
The caller must decode raw input to valid text. Rules neither normalize
nor count user-perceived characters.

The [consumer](../src/main.ternlo) checks page numbers and text limits. The
[offline check](../CONTRIBUTING.md#run-the-validation-example) copies just
the consumer, library and reviewed workspace inputs to a fresh directory.
It calls the compiled pure entry point on OTP. The pinned Ternlo launcher
requires a Grants argument and supervisor and output authority
([upstream review](https://github.com/gonz0w/Ternlo/issues/13)).

## Proposed modules

| Responsibility | Contract | Keep outside |
| --- | --- | --- |
| Validation | Pure rules, bounded inputs, structured errors | Forms, HTML and localization |
| PostgreSQL | Checked statements, scoped handles, deadlines, explicit migrations and rollback guidance | ORM, silent DDL, application schemas |
| Sessions | Opaque identifiers, replaceable storage, rotation, expiry and revocation | Cookie attributes and redirects |
| Identity | Reviewed provider integration, issuer and subject mapping, explicit verification state | Browser callback routing and local role assignment |
| Permissions | Principal, resource, operation and explicit denial | Site roles and editorial powers |
| Limits | Bounded keys, quotas, retry information and store failure policy | Trusted proxy selection and response headers |
| Audit | Minimal structured events with explicit redaction and sink policy | Global logging and indefinite retention |
| Jobs | Transactional outbox, idempotency keys and bounded retries | Mandatory mail dependency or exactly-once promise |
| Mail | Transport contract and deterministic test sink | Mandatory job service and real credentials |

These are proposed responsibilities. Approve concrete package names and dependency
edges through working examples. Avoid a single umbrella dependency. Review
password handling, passkeys, verification and account recovery before creating
credential packages. Keep actual cryptographic operations in trusted providers.

## Consumer boundaries

A CLI calls validation directly. A service passes a scoped database grant and
deadline to a named query. A web adapter verifies browser request integrity and
maps the session to a principal. The consumer checks permissions against the
selected resource and supplies the domain rule. The adapter translates a denial
to a safe response. No library imports Web or assumes a particular website.

Keep versions and compatibility notes per library. For each change, verify
affected dependants and a clean consumer, including rejection of incompatible
ranges. Record any changed grants and review the exact dependency graph.
Recover by restoring the prior reviewed lock and compatible inputs. Database
recovery requires a separately verified data plan. No automatic publishing.

## Fixed-window quotas

The standalone [limits member](../examples/limits/packages/limits/src/limits.ternlo)
takes a trusted nondecreasing tick, a positive quota and window duration,
and a stored count and expiry. Start with two zeros. The first admission
opens a window. At expiry a new window starts. A limited decision returns
the remaining ticks. Only `allow` permits a write. A paused decision has
no retry estimate. Keep policy and tick units consistent for a key.

The [local adapter](../examples/limits/check.exs) serializes each transition
and exposes only the decision and retry delay. Callers supply nonnegative
31-bit surrogate IDs scoped by account or network. Never supply credentials
or raw addresses. The adapter holds two active keys and evicts expired rows
on the next valid update. It pauses on capacity, invalid keys, clock regression
or an unavailable store. The caller owns retention, key mapping and time.
Stop the test process to discard all state. This in-memory example has
no restart persistence or cross-node enforcement. A durable adapter must
commit before allowing a write and reconcile any unknown update outcome.

## Audit events

The [audit member](../examples/audit/packages/audit/src/audit.ternlo)
has no quota dependency. `event(operation, decision)` returns a pair of
categories. Operations are read or write. Decisions are allow, deny,
limited or paused. Unknown fields become `other` and `unknown` respectively.
Pass categories only. Never supply a payload, principal or credential.

Start the pure test sink with an empty list. On success replace it with
the list returned by `record(rows, available, operation, decision)`.
The newest event comes first. The sink returns `unavailable` when offline
and `full` on a third entry. Keep the previous state on failure and report
the missing record. A caller requiring audit must pause the operation on
failure. The consumer owns retention and discards test rows at the end of
each run. This example provides no durable delivery guarantee.

## Resource permissions

The [permissions library](../examples/permissions/packages/permissions/src/permissions.ternlo)
compares a current principal (positive subject ID, verified, active) with
a grant (holder ID, target ID, operation, exclusive expiry tick). It needs
no runtime capabilities. Supply IDs from a single trusted namespace.
The host authenticates the principal and obtains current status, policy,
authorized resource and trusted time on every operation. Deny if a lookup
fails. Never deserialize these tuples from a request or reuse a previous
allow decision. Only a matching live grant permits the requested action.

The [synthetic consumer](../examples/permissions/src/main.ternlo) owns
role names, ownership, and the state change. It uses an inactive grant for
missing roles. This tests the decision boundary without providing login,
persistent revocation storage or browser enforcement.

See [independent account options](ACCOUNTS.md) for the provider comparison and proposed recovery policy.

## Synchronous mail

The standalone [mail member](../examples/mail/packages/mail/src/mail.ternlo)
accepts a positive 31-bit recipient reference, an approved subject
(`Account notice` or `Delivery update`), a body of 1 to 4096 UTF-8 bytes
and an explicit transport callback. It accepts no arbitrary headers.
The trusted adapter owns address resolution, header encoding, deadlines,
credential isolation and exception handling. Never log message content.
The local `discard` sink accepts and forgets the message without delivery.

Only a definite temporary refusal yields `retry`. A permanent refusal
yields `failed`. Check `invalid` inputs before resubmitting. Reconcile
`unknown` with the transport before any retry. An accepted handoff does
not prove receipt. Consumers own retry budgets and idempotency.

## Optional transactional outbox

The [PostgreSQL prototype](../examples/jobs/outbox.sql) uses one immutable
account notice per synthetic item ID. Insert the item and its event in the
same transaction. The event ID is the idempotency key. Never reuse it for
different content. Resolve the destination privately at delivery time.
The fixture uses a migration owner for testing only. A deployed worker
would need a separately reviewed, restricted execution role.

Claim one due event and commit before calling the local transport.
Use the returned event ID and attempt number to finish. Stale completions
cannot update another attempt. A definite temporary refusal allows at most
three total attempts, waiting one then two caller-supplied ticks. Never
start another attempt at or beyond expiry. Expired pending rows remain
ineligible. The owner retains terminal rows through the replay window
and controls later cleanup.

An interrupted worker may leave a row in sending state. Quarantine it
like an unknown outcome. Reconcile against the transport by event ID
before an operator records the verified result. If the outcome cannot
be determined, leave it on hold. Never automatically replay an ambiguous
handoff. This fixture demonstrates a clean restart and a local discard
sink. It cannot establish crash durability or exactly-once delivery.

## Independent upgrades

Pin each preview dependency exactly. Treat a change in the minor version
of a 0.x library as requiring explicit compatibility review. Review interface,
error behavior, transitive dependencies, runtime pin and grants separately.
Do not assume compatibility from matching names or a successful build.

For example, the validation CLI moved from 0.1.0 to 0.2.0 by updating the
member and its exact requirement together. It kept the page check and added
a multilingual name check using the new API. The limits service stayed on
0.1.0 with its own lock. Neither consumer requested a new grant. The
[rehearsal](../CONTRIBUTING.md#rehearse-an-independent-upgrade) runs each
consumer in a fresh local workspace under `.work/`. Roll back
the CLI source, manifest, member, lock and approval as a unit. A rollback
of code alone does not restore a database.
