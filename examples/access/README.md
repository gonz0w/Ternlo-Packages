# Synthetic access decisions

[Run the fixture](../../CONTRIBUTING.md#access-decisions) with the pinned
development compiler. The [consumer](src/main.ternlo) combines two
independent pure libraries. Neither library imports the other or requests
capabilities. All examples use fictional values.

The consumer includes a deterministic test provider. Its scenario names
are local test inputs. Never let request data choose a scenario.
The provider returns either synthetic evidence or a typed cancellation,
refusal or outage. The consumer checks the evidence against the expected
binding, audience and time before returning a `Bound(issuer, subject)`
identity. Missing time and rejected evidence have distinct failure cases.
Only a matching identity proceeds to the record check. For example,
the same provider success passes with a current active record and fails
with a logged-out record.

[Identity](packages/identity/src/identity.ternlo) compares an existing
issuer and subject binding with a provider result and the expected
audience. Equality is exact. Email is absent from the key. Only an active,
verified result in its validity interval passes. Cancellation, refusal
and unavailability all deny access. The host must obtain the result from
a reviewed verifier and retain failure distinctions for its own handling.

[Freshness](packages/freshness/src/freshness.ternlo) compares an observed
revision with the latest revision of the same synthetic record.
Rotation is represented by advancing that revision. Only active records
can pass. Time must be at or after the last observation and strictly
before **both** idle and absolute expiry. Ticks share one fictional
time scale. The consumer denies access if time is unavailable.

These predicates cannot authenticate a caller. All input values are
forgeable outside the trusted fixture. A real host must bind identity
and record to the same principal and scope, obtain fresh trusted state,
and recheck before committing a protected operation. This example
neither validates tokens nor creates, rotates or persists sessions.
It exercises no browser, clock, external provider or store integration.
The test provider models the result of verification. It does not implement
an OpenID Connect exchange or select a native dependency.
