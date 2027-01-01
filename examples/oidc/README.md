# Local OpenID Connect evaluation

[Issue #8](https://github.com/gonz0w/Ternlo-Packages/issues/8) pairs the
[typed access fixture](../access/README.md) and [session host](../../packages/sessions/README.md)
with a disposable Keycloak realm. Only this example loads the [locked client](mix.lock).
No application dependency, browser integration, release or production approval.

## What is exercised

The [driver](check.py) creates one fictional user with a generated password,
one public client requiring S256 and a fresh TLS certificate. It starts a
separate JVM with a memory database on IPv4 loopback. No admin account,
external issuer, proxy, redirect following or callback listener is needed.
The driver trusts only that certificate, checks discovery against fixed paths
and selects RSA signing keys marked RS256. It submits the test form once
to the same provider and passes the callback query over a private pipe.
Only the fixed token endpoint accepts an exchange. Responses are limited to
256 KiB, with five-second socket timeouts and a two-minute overall alarm.

The [client](check.exs) uses [oidcc](https://hexdocs.pm/oidcc/oidcc_authorization.html)
for code flow, mandatory PKCE and [ID token validation](https://hexdocs.pm/oidcc/oidcc_token.html).
One process owns one 60-second attempt with independent random state,
verifier and nonce. A callback consumes the attempt even on failure.
Synthetic cases cover cancellation, missing or duplicate parameters,
conflicting results, wrong state or issuer, expiry and second use.
Cancellation ends the attempt before exchange. The signed Keycloak token
must fail with a different expected issuer, audience or nonce and after
actual expiry. The Ternlo binding also rejects the exact expiry boundary,
future issuance, wrong authorized party, missing or changed subject and
the same email on a different subject. Only the exact issuer and subject
pair can open the single-principal memory domain.

A successful run issues and rotates the local session, rejects the stale
operation, commits one fresh effect once and denies verification after
logout. Local logout makes no claim about provider logout. Failed checks,
provider outages and rotation failures abort the run. An uncertain effect
is never retried. The domain closes on exit. Use the separate session suite
for fault injection. Never run the Elixir file directly or capture pipe
traffic. The driver suppresses child logs and reports stages and line
numbers only. Browser binding, cookies for an application, recovery,
refresh, key rollover and multi-user storage remain outside this evaluation.

## Inputs and limits

Tested on macOS 27.4 arm64, Python 3.14.7, OpenSSL 4.1.0, OTP 29.0.5,
Elixir and Mix 1.20.4, with the [session pin](../sessions/README.md).
Review the [candidate assessment](https://github.com/gonz0w/Ternlo-Packages/issues/48#issuecomment-8289840107)
and upstream notices before reuse.

* [oidcc 3.9.2](https://hex.pm/packages/oidcc/3.9.2) depends on jose
  1.11.13 (MIT), telemetry 1.4.3 and telemetry_registry 0.3.2, which also
  uses telemetry. The other three packages use Apache-2.0. The production
  graph excludes Igniter and test dependencies. Mix and rebar3 execute
  dependency build code. No additional shared library appeared in these
  builds. The client starts inets, ssl and public_key and relies on OTP
  native crypto. Checks require JOSE crypto fallback disabled, OTP JSON
  and no telemetry handlers. Python uses its own TLS stack for transport.
* [Keycloak 26.8.4](https://github.com/keycloak/keycloak/releases/tag/26.8.4)
  (Apache-2.0) includes 483 JARs. The terminal, Byte Buddy agent, JNA and
  two Linux epoll JARs include native payloads. The
  [Temurin 21.0.13.1+2 runtime](https://github.com/adoptium/temurin21-binaries/releases/tag/jdk-21.0.13.1%2B2)
  includes native code and per-module legal notices. Keep both distributions
  separate from application artifacts. Archive hashes and Hex checksums
  establish input identity only. No independent signature verification,
  exhaustive transitive advisory clearance or redistribution review.

## Reproduce with separate approval

Obtain approval for the exact inputs, loopback run, storage and cleanup
first. Reserve 2 GiB under ignored `.work/oidc8` and check free space.
Follow the [paired checks](../sessions/README.md) first with a reviewed
`TERNLO_ROOT`. Use a trusted PATH, Hex and rebar3. Review both archives
against the upstream release digests and the lock against Hex. From the
repository root in a fresh shell with no existing evaluation directory:

```sh
set -eu
umask 077
df -h .
mkdir .work/oidc8
cp examples/oidc/mix.exs examples/oidc/mix.lock .work/oidc8/
(
  cd .work/oidc8
  curl --proto '=https' -fL -o keycloak.tar.gz https://github.com/keycloak/keycloak/releases/download/26.8.4/keycloak-26.8.4.tar.gz
  curl --proto '=https' -fL -o java.tar.gz https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.13.1%2B2/OpenJDK21U-jre_aarch64_mac_hotspot_21.0.13.1_2.tar.gz
  shasum -a 256 keycloak.tar.gz java.tar.gz
  export HEX_HOME="$PWD/hex" MIX_ENV=prod
  mix deps.get --check-locked
  mix hex.audit
  mix deps.compile
)
export ACCESS_OUT="$PWD/.work/access"
mix format --check-formatted examples/oidc/*.exs
python3 -B examples/oidc/check.py
```

The driver checks both archive digests against the constants in
[check.py](check.py) before extraction, compares the project and lock
copies, and verifies the access build. Only use reviewed clean build
directories. Expect a single PASS after the provider stops. On normal
exit or a handled failure the driver retires its temporary directory.
After interruption confirm shutdown of this run's processes before
removing private state. Record the revision, input identities, result and
limits. Retire only the authorized disposable evaluation directory after
review. To withdraw the evaluation stop launching it and remove this
standalone example. No permanent realm, service or package grant remains.
