# Offline session presentation

This [Packages #57](https://github.com/gonz0w/Ternlo-Packages/issues/57)
experiment models a greeting, a form and one protected board submission.
It uses the [reviewed host and access build](../sessions/README.md) and the
[existing session owner](../../packages/sessions/session_host.exs).
Follow that guide through the build step. With the pinned TERNLO_ROOT set,
run from the repository root.

```sh
examples/browser_session/check.sh
```

The ordinary session fixture deliberately remembers its delivered identifier.
That behavior alone cannot establish whether a new request presented a cookie.
The offline fixture binds a separate local recipient when opening the domain.
The recipient models the synthetic client's cookie jar. Selectors choose
a missing, wrong, previous or current input inside that process. Only the
private primitive exchange sees the value. No browser or socket is involved.

The coordinator waits for readiness on one request reference and purpose.
The owner sends the matching marker and then the primitive challenge on the
same ordered channel. The recipient answers once and clears the input.
Private delivery is acknowledged before owner confirmation. The simulated
client publishes the staged cookie only after confirmation. Each exchange
uses one absolute deadline. A failed handoff, cancellation after staging,
unexpected marker or incomplete exchange retires the disposable domain.
The compiled freshness predicate sees only the existing redacted projection.

A greeting reads membership without renewing the session. A form request
also stages a distinct proof in a second primitive owner with its own
recipient. It has no board access. A replacement retires the previous form
before staging. Each request has two seconds, measured independently of the
proof's 30-second lifetime. The session owner caps proof expiry at the
45-second idle and 60-second absolute session limits. Equality expires.

The domain fixes one member, one board and one operation (POST /feedback).
Prepare verifies both presentations and binds a nonblank message of up to
120 Unicode code points to the submission. Only the local coordinator sees
the ticket. Commit rechecks the exact request, deadline, generation, proof
slot and owner, current permission and expiry. One row replacement consumes
the proof, appends the message, renews idle time and records the receipt.
The offline board holds at most 32 messages.

Cancellation before commit prevents the write. The coordinator records the
submission before dispatch and blocks further submissions on an unknown
outcome. The owner keeps the receipt across reads and recovery. Lookup is
read-only. Only after observing a matching commit does the coordinator
acknowledge it to the owner and wait for confirmation before resuming.

An explicit queue denial allows a new form. A timeout with no matching
receipt leaves the coordinator blocked, even if an earlier receipt exists.
Discard the disposable domain if the outcome cannot be confirmed. This
loses its in-memory evidence. There is no automatic retry.

The tests exercise memory and private ETS with simulated client inputs,
outages and disconnects. They use both elapsed time and a controlled clock
for exact boundaries. HTTP parsing, browser rendering and deployment are
outside this experiment. It does not change a consumer pin.
