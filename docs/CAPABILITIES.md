# Capability review across projects

Use standalone synthetic examples. The journal is deferred and is not a prerequisite. The following M18 observations are design inputs.
Recheck against the accepted upstream revision before implementation.

| Consumer need | Observed constraint | Owning analysis | Upstream review |
| --- | --- | --- | --- |
| Public slug and HTML form response | The REST adapter binds numeric scopes and service identities and returns JSON. | [HTTP](https://github.com/gonz0w/Ternlo-Web/issues/3) | [Ternlo 2](https://github.com/gonz0w/Ternlo/issues/2) |
| Session issue and expiry | No general entropy and clock handles identified in the standard package inventory. | [Primitives](https://github.com/gonz0w/Ternlo-Packages/issues/3) | [Ternlo 3](https://github.com/gonz0w/Ternlo/issues/3) |
| Visible articles and authorized writes | Checked SQL expects a pair of scopes and restricted types, comparisons and ordering. | [Queries](https://github.com/gonz0w/Ternlo-Packages/issues/4) | [Ternlo 4](https://github.com/gonz0w/Ternlo/issues/4) |

## Routing a new gap

1. Reproduce on pinned inputs with the smallest fictional fixture. Include the
   expected result, actual behavior, source location and a rejection case.
2. Check application policy first, then the package or browser adapter, then runtime
   contracts. Keep browser behavior in Web and shared libraries in Packages.
3. Search the relevant trackers including closed decisions. Link an existing request
   wherever possible. For a new language gap, the authorized lead files a
   review question in [Ternlo](https://github.com/gonz0w/Ternlo/issues) under
   its current triage rules. Link the consumer issue both ways. No upstream
   assignment, milestone, implementation demand or change to another checkout.
4. Ask for an existing path, separate proposal, deferral or decline. Identify
   affected consumers, compatibility needs and a safe alternative. Block only
   the affected step. Never bypass access controls to keep a demo moving.
5. Record the decision on the consumer issue. Verify the actual pinned package
   or runtime before treating a dependency as satisfied. A closed discussion
   alone proves no capability. Keep confidential reports on a private channel.

## Session capability inventory

Reviewed [Ternlo 24079bb](https://github.com/gonz0w/Ternlo/tree/24079bbf56c95be938c57486985f6b6325459725/compiler)
with the [validation toolchain](../CONTRIBUTING.md#run-the-validation-example).
The following handles are **proposed**. No executable session API is available
in this workspace.

| Need | Observed on the pin | Proposed owner and limit |
| --- | --- | --- |
| Secure entropy | `src/ternlo_worker.erl` uses private randomness for a nonce. | A trusted issuer supplies the sessions package with a fresh opaque ID for one store scope. No raw generator access. |
| Time | `src/ternlo_rt.erl` constructs relative deadlines from monotonic time. They cannot establish persisted expiry across restarts. | A scoped clock supplies comparable instants for sessions. The store owns expiry and invalidation. |
| Opaque IDs | The runtime uses references for local authority. No portable session ID facility was identified. | Sessions own rotation and revocation. Only the designated adapter can transport an ID. Keep it out of diagnostics and audit fields. |
| Secret verification | `src/ternlo_web.erl` compares service token hashes internally. | Identity calls a reviewed provider scoped to one purpose. Return a decision or failure. Keep verifier material inside the provider. |

Inspect `compiler/lib/ternlo/stdlib.ex` and `ecosystem.ex` alongside
`ternlo pkg std`. To repeat the declaration probe, run this from the
compiled, pinned compiler directory. It reads no credentials or service data.

```sh
mix run --no-compile --no-start -e '
for cap <- ["output", "entropy", "clock", "secret_verification"] do
  m = %{"name"=>"fixture","version"=>"0.1.0","dependencies"=>%{},"capabilities"=>[cap]}
  try do
    ^m = Ternlo.Ecosystem.manifest(m, false)
    IO.puts(cap <> " accepted")
  rescue
    e in Mix.Error -> IO.puts(cap <> " " <> e.message)
  end
end'
```

The control `output` passed. Each other name produced `K1101 invalid capabilities`.
This checks declaration names only. The standard library inventory and
runtime sources above also show no supported scoped path for these needs.
Recheck [the upstream decision](https://github.com/gonz0w/Ternlo/issues/3)
against a pinned implementation before enabling any consumer.

### Proposed denial traces

Use a fictional store A, a clock at tick 10 and a handle valid until tick 11.
The host grants only the required operation and store. Check scope, expiry
and revocation on each use, including before committing a pending change.
These are contract walkthroughs pending runtime support.

| Synthetic event | Expected observation |
| --- | --- |
| Issue with no issuer or a store B handle | Deny before allocating an ID or writing to A. |
| Use at tick 11, after revocation, or with an unavailable clock | Deny. No read of protected data, renewal or new session. |
| Entropy unavailable during issue or rotation | Return unavailable. No replacement ID or partial write. Never extend the old expiry. |
| Provider rejects or cannot verify | No verified principal or session. Distinguish refusal from unavailability internally. |
| Successful rotation, then use of the old ID | Replace atomically. Reject the old ID and reject the replacement after logout or expiry. |

Record only the operation and outcome category. Never include a supplied
value, identifier or provider response. Browser transport belongs to Web.
