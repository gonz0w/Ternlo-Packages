# Library design

## First consumer

Build a tiny validation library and consume it from a separate CLI workspace.
Use one valid value and one rejected value. Return a field path and stable error
code, leaving localized messages and rendering to callers. The consumer should
declare only validation, require no effects and resolve from reviewed offline
inputs. Record the exact supported toolchain and working commands in the first
implementation. No browser, database, registry service or journal is needed.

Use the accepted Ternlo package guide to verify the manifest, workspace resolution,
capability allowlist, lock and approval workflow. Begin with a root manifest,
a packages/validation member with its own manifest, source and tests, and an
isolated consumer fixture. Verify that a changed input invalidates approval.
Do not regenerate a trusted approval as part of an ordinary test.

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
