# Browser-free revocable session example

[Packages #45](https://github.com/gonz0w/Ternlo-Packages/issues/45) exercises
[Ternlo #165](https://github.com/gonz0w/Ternlo/issues/165) under the
[accepted adapter design](https://github.com/gonz0w/Ternlo/issues/3#issuecomment-8288400494).
The [accepted development pin](https://github.com/gonz0w/Ternlo/issues/3#issuecomment-8290033139)
pairs Ternlo below with Packages baseline `8841b9f802cebb97be2d137286395c7faf179d61`.
This consumer now uses the [shared adapter](../../packages/sessions/README.md).
It requires only reviewed first-party source and the existing OTP toolchain.

## Reproduce

Use a clean, reviewed Ternlo checkout at
`412828929d27d89dbe101ed0c4eedb196964cba9` (merged Ternlo #166),
OTP 29.0.5 and Elixir 1.20.4 on macOS arm64. The script checks the host
source digest and reviewed access lock. Both modules check interface
version 1. Review the pinned
compiler, runtime, adapter and consumer before executing them. The digest
does not establish trust. No release, persistent store, browser or services
are required. From the Packages root, set `TERNLO_ROOT` to that checkout.

```sh
export PATH="$TERNLO_ROOT/compiler/bin:$PATH"
ternlo pkg review examples/access
```

Review [access](../access/README.md), its lock, all three sources and
manifests. Require only the capability-free consumer, identity and
freshness. After checking storage and the reviewed digest, follow the
[access checks](../../CONTRIBUTING.md) with this compiler. Approve only
the reviewed lock locally. Build into a fresh ignored directory.

```sh
ternlo pkg approve examples/access REVIEWED_SHA256
ternlo format --check examples/access
ternlo check examples/access
ternlo test examples/access
ternlo build --out .work/access examples/access
examples/sessions/check.sh
mix format --check-formatted examples/sessions/*.exs packages/sessions/*.exs packages/sessions/test/*.exs
```

Expect seven access tests and eight verified artifacts. One fresh VM runs
ten [standalone tests](../../packages/sessions/test/consumer_test.exs)
without the example, including live idle expiry on memory and private ETS.
Another runs 43 session tests with the fixture.
The example uses only the compiled freshness function from that build.
Never add an unreviewed directory to the BEAM path. A failed prerequisite
must stop the example. To retire it remove the explicit adapter and host
inclusion and discard the disposable domain. No application pin is changed.

## Boundary and evidence

[The consumer](consumer.exs) checks the fixed adapter interface before startup.
[SessionHost](../../packages/sessions/session_host.exs) owns one synthetic principal, resource and
effect per domain. The monitored launcher is the sole application caller.
A private local transport receives one delivery and presents it on a fresh
challenge in a later call. The sensitive owner holds the host binding.
The compiled predicate executes in the caller with redacted generation,
status and relative tick data only. Its result cannot commit an effect.

The serialized owner authorizes one pending operation against the current
slot, generation, caller and deadlines. Another verification replaces the
pending operation. Logout, replacement or owner revocation invalidates it.
Rotation rechecks the original lifetime, caller and request deadline after
presentation and staging. A staging failure leaves the old verifier intact.
Once staging succeeds, a failed recheck discards the replacement and pending
operation. A timely replacement starts its idle interval at commit and keeps
the original absolute deadline.
The owner updates the session, consumption, counter and latest receipt as
one row in process memory or private ETS. Both stores share the transition
code and lose authority on restart. This makes no database atomicity claim.

[The tests](session_test.exs) place revocation between completed calls, so
the writer remains available. They also exercise a controlled clock, real
OTP entropy, a discarded acknowledgement and the most recent receipt.
A synthetic outage makes row reads unavailable while the owner stays alive.
Consumption returns `unavailable` before writing. Recovery clears pending
authority before reopening the same row to callers and preserves the last
committed receipt and effect count. Only fresh verification permits a new
operation. This models a known pre-write outage on both local stores.

Recovery at tick 9,999 allows a fresh verification. At the idle deadline
of 10,000 it cannot revive the session. Fixed faults also return
`unavailable` at staging, presentation or the admission clock read.
Failed rotation preparation preserves the active verifier but drops the
pending operation on provider outage. Recovery requires fresh verification
before another effect. These are adapter-level simulations. No OTP service
is stopped or replaced.

The delayed-request tests queue a consumption call while the synthetic owner
is suspended and use an absolute monotonic timer to release it after its
deadline. Rejection retires only the matching operation. An expired duplicate
cannot cancel a newer verification. The timely control commits once.

After an unknown outcome the sole client may inspect the receipt or discard
the domain. It must never retry the action. The [fixture](fixture.exs) asks its owner to
return an unknown outcome after recording a successful write. It does not simulate a VM failure or network.
Tests use a disposable VM with a single predicate trace on synthetic values.
Do not enable tracing on the credential owner or recipient.

No general session package permission, durable recovery, HTTP transport,
production authentication or isolation of arbitrary BEAM code is provided.
Separate review, merged verification and a new pin are required for adoption.
