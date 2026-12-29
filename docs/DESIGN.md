# Library design

## First consumer

The [root CLI](../ternlo.json) pins the local [validation
member](../packages/validation/ternlo.json) at 0.1.0. Each owns its own SemVer
version. This repository maintains the library. The CLI owns the field name,
the example values and how to handle an error. Neither requests any capability.
Both import the compiler's standard assertions for tests.

Import `packages.validation` and call the pure function
`positive(path: String, value: Int) -> Result<Int, (String, String)>`.
Positive integers return unchanged in `Ok`. Zero and negative integers
return `Err((path, "positive"))`. The path is a caller-supplied field label.
Use a stable label free of private data. The library does no parsing,
translation or rendering.

The [consumer](../src/main.ternlo) checks both outcomes. The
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
