# Package maintenance and release checklist

All five inputs below are **local source previews**. No distributable
artifact, registry publication, support period or release is approved.
The jobs and migration fixtures are examples. Design proposals and upstream
capability reviews are not packages.

| Member | Preview | Reproduction |
| --- | --- | --- |
| validation | 0.2.0 | [CLI and rejection tests](../CONTRIBUTING.md#run-the-validation-example) |
| limits | 0.1.0 | [Quota service](../CONTRIBUTING.md#quota-example) |
| audit | 0.1.0 | [Bounded sink](../CONTRIBUTING.md#audit-example) |
| permissions | 0.1.0 | [Resource checks](../CONTRIBUTING.md#permissions-example) |
| mail | 0.1.0 | [Synchronous consumer](../CONTRIBUTING.md#synchronous-mail-example) |

## Local rehearsal

Prepare the reviewed inputs and verified builds above. Use the retained
validation run name printed by the CLI check in place of RUN below.

```sh
python3 -B tools/check_candidates.py .work/RUN/build
```

The [checker](../tools/check_candidates.py) compares each independent
manifest and locked graph, reports the member version and source digest,
reruns tests, verifies existing artifacts and checks rejection of an
incorrect operator pin. It does not authorize a lock or contact a registry.
Stop on any mismatch. Investigate against the last reviewed source and
receipt before repeating. A local pass establishes only the tested host.

## Before proposing a release

- [ ] The maintainer names the package owner, supported host and toolchain,
  exact Git revision, target audience and support period. Choose SemVer
  independently for each member. Review compatibility of public types,
  errors, storage and capabilities. Require explicit migration review for
  minor changes before 1.0. Never replace existing version contents.
- [ ] Record source and artifact digests, build commands, lock, approvals,
  inventory and provenance. Check direct and transitive sources, maintainers,
  grants, known advisories and removal routes. Compare the inventory with
  what will actually ship. Include host and runtime requirements separately.
- [ ] Review the [license](../LICENSE) and preserve its copyright, conditions
  and disclaimer in source or accompanying binary materials as applicable.
  Check every bundled dependency and retain third-party notices, including
  the [Temper license](../.agent-temper/LICENSE) if redistributed.
- [ ] Verify the exact candidate from clean reviewed inputs. Exercise the
  [upgrade and rollback](../CONTRIBUTING.md#rehearse-an-independent-upgrade)
  path, denied operations and affected consumers. Record failures, limits,
  reviewer and hosting gates. Obtain independent review before integration.
- [ ] Obtain separate maintainer authorization for any signing, publication
  and distribution. Keep signing material outside the project. No release
  action is part of the rehearsal.

## Maintenance and withdrawal

The package owner monitors advisories and supported dependency versions.
Use the [private reporting route](../SECURITY.md) for sensitive findings.
Assess affected versions and consumers, coordinate a fix and publish
reviewed remediation guidance only with maintainer authorization.

For deprecation, announce affected versions, replacement, migration
steps and the support end date before removal. For a bad release, pause
distribution, preserve evidence and identify affected locks. Restore a
previously reviewed compatible version and its matching graph, then
recheck consumers. If reverting stored data is unsafe, hold writes and
use a reviewed recovery plan. Issue a corrected new version after review.
