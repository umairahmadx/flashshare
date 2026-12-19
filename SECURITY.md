# Security Policy

## Supported versions

| Version | Supported |
|---------|-----------|
| 1.3.x   | ✅ |
| < 1.3   | ❌ |

## Reporting a vulnerability

Please **do not** open a public issue for security vulnerabilities. Instead,
report it privately using GitHub's
[private vulnerability reporting](https://github.com/umairahmadx/flashshare/security/advisories/new)
or contact the maintainer through GitHub.

Include:

- a description of the issue and its impact,
- steps to reproduce (proof-of-concept if possible),
- affected platform/version,
- any suggested fix or mitigation.

We aim to acknowledge reports within 72 hours and will credit reporters in the
advisory unless you prefer to stay anonymous.

## Security model (summary)

- Flash Share is a client for the third-party `storage.to` API. Uploads and
  share links are stored by storage.to under its own terms and security model.
- There are no user accounts. The visitor token is a random anonymous quota id;
  owner tokens authorize deletion and option changes for individual shares.
- Tokens and passwords are never written to the in-app event log. Request
  headers are not logged; presigned URL query strings are stripped; sensitive
  body keys are redacted.
- Passwords are sent only to the owner-only API endpoint over HTTPS and are not
  persisted locally (only a `locked` boolean is stored).
- Local history and tokens are stored in `SharedPreferences`
  (`localStorage` on web) and are not encrypted at rest. Treat the device /
  browser profile as trusted; clearing site data removes local history and
  owner tokens.
- The bundled web proxy forwards only to `https://storage.to/api`, allowlists
  headers, strips upstream `Set-Cookie`, limits request body size, and is not an
  open proxy.
- Android disables application backups and cleartext traffic. Release builds
  should be signed with a private keystore via `android/key.properties`.
