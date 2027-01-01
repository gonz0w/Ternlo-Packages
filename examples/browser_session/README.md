# Offline session presentation

This first [Packages #57](https://github.com/gonz0w/Ternlo-Packages/issues/57)
experiment covers the signed-in greeting decision before form issuance.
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

The greeting can return a membership decision, never a consumable counter
operation. This trace does not issue a form proof or append a message.
The distinct proof owner, proof lifetime across admissions, atomic board
transition and disconnect reconciliation remain under #57. This fixture
cannot establish browser support or change a consumer pin.
