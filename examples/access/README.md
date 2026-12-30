# Synthetic access decisions

[Run the fixture](../../CONTRIBUTING.md#access-decisions) with the pinned
development compiler. The [consumer](src/main.ternlo) combines two
independent pure libraries. Neither library imports the other or requests
capabilities. All examples use fictional values.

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
It exercises no browser, clock, provider or store integration.
