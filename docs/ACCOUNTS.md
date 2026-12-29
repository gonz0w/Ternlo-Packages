# Independent account options

This design review recommends evaluating a provider-managed account first
when independent enrollment is needed. No provider, dependency, security
policy change or credential handling is approved. The synthetic cases below
describe proposed outcomes, not tested provider behavior.

## What a package would need

| Approach | Trusted operation | Ownership and tradeoffs |
| --- | --- | --- |
| Local passwords | A reviewed binding to a maintained verifier such as [libsodium](https://doc.libsodium.org/password_hashing/default_phf) can use Argon2id. | The operator must budget memory and concurrency, protect verifier storage, plan upgrades and rehash, and maintain native builds. A verifier alone supplies no recovery service. No binding was selected. |
| Provider-managed sign-in | [Keycloak](https://www.keycloak.org/docs/latest/server_admin/) documents password policy, WebAuthn passkeys, email verification and backup codes. | This consolidates enrollment and recovery, but adds an operational service, configuration review, upgrade testing and a dependency on its availability. A backup code covers a factor, not proof of account ownership by itself. |
| Passkeys with a separate relying party | A maintained [WebAuthn](https://www.w3.org/TR/webauthn-2/) implementation verifies the ceremony, including challenge, origin, relying party and user verification. | A separate integration must own credential binding, deletion, device loss and recovery. Browser interaction belongs to Web. Prefer provider support until those duties have a reviewed owner. |

A package consuming a verified identity needs a trusted issuer and subject,
audience, freshness, verification state and revocation status. Never use
email as the linking key. Keep cryptographic operations and secrets inside
the reviewed provider. If verification or revocation state is unavailable,
deny protected actions. Do not silently fall back to a weaker login.

## Proposed recovery policy

Require recent phishing-resistant authentication with user verification
before privileged operations or changes to factors. After recovery, revoke
old sessions and lost credentials, notify previously verified channels,
and require fresh enrollment and independent approval before restoring
privileged access. If there is no usable enrolled factor, hold the account
for a separately reviewed identity recovery process. Email possession
alone cannot authorize a reset. See [NIST authentication and authenticator
management](https://pages.nist.gov/800-63-4/sp800-63b.html) and
[OWASP recovery guidance](https://cheatsheetseries.owasp.org/cheatsheets/Forgot_Password_Cheat_Sheet.html)
for the design references.

| Synthetic walkthrough | Expected outcome |
| --- | --- |
| Enroll A with an address also claimed by B | Keep identities separate. Bind the new factor only after provider verification. A pending address grants no privileges. |
| A requests recovery twice | Apply bounded request limits. Use a short-lived, purpose-bound provider challenge. Reject expired or consumed challenges atomically. Completion requires the recovery policy above. |
| A loses a device | Use an independently enrolled factor or enter review. Revoke the lost device and existing sessions. Keep privileged access suspended. |
| A presents an already revoked credential | Deny before issuing a session, even if an earlier verification succeeded. Record only the outcome category. |
| Requests name A and an unknown account | Use the same public acknowledgement, response class and timing policy. Queue delivery privately. Test timing and rate-limit behavior before adoption. |

## Adoption gates

Before handling credentials, require maintainer approval and separate
bounded issues for each approved provider integration, recovery and
revocation path, and privileged access enforcement. Record exact versions,
license, provenance, transitive and native dependencies, patch owner,
advisory monitoring, upgrade rehearsal and removal or migration plan.
Require independent specialist review of the selected configuration,
failure cases, enumeration controls and recovery evidence. No live service
or secrets were used in this evaluation.
