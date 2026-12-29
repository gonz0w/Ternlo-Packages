# Security policy

Design stage. No supported release or live testing target exists. Use GitHub
private vulnerability reporting if enabled. Otherwise request a private channel
from the maintainer without disclosing details. Never post secrets, sensitive
logs or private reports in public issues.

## Review boundaries

- Start with no capabilities. Pass the narrowest handle explicitly. Reject
  missing, expired or revoked authority and test each failure. Review callbacks,
  transitive dependencies and actual runtime grants alongside declarations.
- Keep trusted operations in reviewed runtime facilities. No arbitrary native
  loading, new cryptographic algorithms or silent fallback when entropy, time,
  storage or provider verification fails.
- Keep identifiers opaque. Redact tokens, private fields and delivery addresses.
  Use synthetic fixtures and controlled local sinks. Do not link accounts by
  email alone. Verify issuer, subject and intended audience.
- Bind query parameters, enforce scopes and isolate migration privileges.
  Bound input, concurrency, retries and deadlines. Reconcile unknown write
  outcomes before retrying. Preserve a recovery path for state changes.
- Treat a lock or signature as evidence of identity. Review source, maintainer,
  provenance, version, license, grants and supported removal path independently.
  Document changed dependencies and review locks outside normal execution.
- Leave cookies, CSRF, trusted proxies and response caching to browser adapters.
  Verify denied operations without an HTTP server. Document consumer obligations
  and obtain separate review before recommending public use.
