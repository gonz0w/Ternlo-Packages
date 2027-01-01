# Browser-free sessions

[Packages #7](https://github.com/gonz0w/Ternlo-Packages/issues/7) uses the
[accepted development pin](https://github.com/gonz0w/Ternlo/issues/3#issuecomment-8290033139).
Use Ternlo `412828929d27d89dbe101ed0c4eedb196964cba9` and the Packages
baseline `8841b9f802cebb97be2d137286395c7faf179d61` with this change.
The repository's default compiler pin and library grants are unchanged.

## Calling the adapter

Follow the [paired build](../../examples/sessions/README.md) to review and
verify the host binding and the unchanged access build. In a trusted local
BEAM instance, statically include the pinned `session_primitives.exs` and
[session_host.exs](session_host.exs) with the verified `packages.freshness`
module on the code path. The [standalone consumer](test/consumer_test.exs)
uses only these inputs. Never load example helpers into an application.
This adapter runs on the host. Ordinary Ternlo code has no provider grant.

The launcher selects a store and lifetime policy for each authenticated
context. Keep each returned handle with the process that opened it. Each
domain owns one principal's private recipient and one synthetic protected
counter. A separate handle gets a separate owner and store, even with the
same store selection. No caller-provided operation or callback runs inside
the commit.

```elixir
alias Packages.SessionHost, as: Sessions
{:ok, domain} = Sessions.open(:ets, %{idle_ms: 10_000, absolute_ms: 60_000})

try do
  :ok = Sessions.issue(domain)
  :ok = Sessions.collect(domain)
  {:ok, operation} = Sessions.verify(domain)
  :committed = Sessions.consume(domain, operation)
  :committed = Sessions.receipt(domain, operation)
  :ok = Sessions.logout(domain)
after
  Sessions.close(domain)
end
```

The example shows the successful path. Match failure results explicitly in
a consumer. Only `:committed` confirms the counter change.

- `open/1` uses the durations above. `open/2` requires exactly those two
  keys with positive integer milliseconds and idle no greater than absolute.
  Only `:memory` and private `:ets` are accepted. Both discard state on
  owner exit. Calls have a two-second budget independent of session age.
- `issue/1` and `rotate/1` stage one opaque identifier. Call `collect/1`
  once within the original budget. The private local recipient handles
  delivery and later presentation. No token goes into the handle, store,
  receipt, checked code or caller result. Keep all handles out of logs.
- `verify/1` uses the compiled predicate on a redacted projection. Its
  returned reference is local, short-lived and usable once. `consume/2`
  rechecks the current session, renews idle time and records the effect and
  latest receipt in one serialized row transition. Rotation preserves the
  original absolute deadline. Equality at either expiry denies access.
- `logout/1` requires presentation. `revoke/1` lets the trusted owner
  invalidate directly. Both retire pending operations. `effects/1` reads
  the synthetic count. `close/1` discards the domain.
- `:denied` rejects the action. `:unavailable` signals a missing prerequisite
  or known failure. On `:unknown`, never resubmit. Inspect `receipt/2` for
  the original operation or discard the domain. An unknown receipt does
  not establish that a write failed.

The two store implementations share the same serialized transitions.
Replacing either with a durable backend would require a separate review of
atomicity, time and recovery. There is no external database write, browser
transport, cookie policy, production login or isolation from untrusted
code in this VM. To retire the adapter, close its domains and remove the
explicit source inclusion.
