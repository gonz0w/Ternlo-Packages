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
The following general package handles remain **proposed** on that baseline.
For browser-free sessions, the [accepted development decision](https://github.com/gonz0w/Ternlo/issues/3#issuecomment-8290033139)
permits the [trusted host adapter](../packages/sessions/README.md) with
Ternlo `4128289` and Packages baseline `8841b9f`. This adds no manifest
permission. Recheck the exact inputs with the paired suite before use.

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

## Checked PostgreSQL plans

Run [the synthetic probe](../tools/check_sql.exs) from this workspace after
[compiler setup](../CONTRIBUTING.md#run-the-validation-example). It uses
Ternlo 24079bb without a PostgreSQL server.

```sh
script="$PWD/tools/check_sql.exs"
(cd .work/ternlo/compiler && mix run --no-compile --no-start "$script")
```

The fixture uses `site_id` and `channel_id` as the two required bigint
key prefixes. The host selects both from authorized context. Neither comes
from a free-form request parameter. A comment channel represents one thread.
Use separate plans and grants for each operation.

| Need | Checked result | Safe consumer boundary |
| --- | --- | --- |
| Public article by slug | The equality lookup with limit 1 accepts a bound string. A nullable summary maps to `Option<String>` inside the result list. | Use a read-only plan over a scoped projection containing only currently visible rows. Distinguish an empty list from a row with no summary. |
| Publication cutoff | Even with integer ticks, `published <= $4` fails. The pinned type list in `compiler/lib/ternlo/sql.ex` has no timestamp. | Maintain visibility separately only where freshness is assured. Otherwise decline the read. Never expose drafts by dropping the cutoff. |
| Comment pages | Ordering by unique ID alone with limit 20 passes. A two-column order and a strict cursor predicate each fail. Limit 101 and a missing scope also fail. | Offer only a first page where ID order is acceptable. For chronological continuation require a bounded comparison on the same ordered pair of posting time and unique ID. |
| Member comment | The scoped insert with a matching conflict key passes parsing. A direct insert on a read-only handle returns `Denied` before checkout. | Require an authorized member for that thread and a write transaction with a restricted plan. Deny unrelated principals before issuing a handle. A conflict returning no row is not proof of ownership. |

The probe checks syntax, signatures and direct denial. It does not establish
database privileges, successful transaction execution or isolation in a live
store. The direct denial also applies to writes outside a transaction.
`compiler/src/ternlo_db.erl` prepends the scope and checks transaction write
authority. Application membership remains a separate decision.

[Upstream review](https://github.com/gonz0w/Ternlo/issues/4) asks whether
existing checked plans can express the missing semantics. If needed, consider
bound time comparisons with explicit units and a bounded two-key cursor
before widening the query grammar. Preserve the scope prefix, nullability,
parameter binding and row cap. No unrestricted SQL fallback.
