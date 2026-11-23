# Security hardening status — 3105 (2026-11-23)

This branch is private-source and distributes authorized data through a
private Supabase bucket, mediated by a license-checking Render API.
**No client-side protection can guarantee that run-time data is not extracted.**

## Applied and verified

- Original patch datasets and archived .3105 files were removed from this
  working branch **after** their byte-level archival in Supabase Storage.
  Historical Git commits may still retain the original files.
- The protected Codemagic workflow excludes local packages, embedded target
  paths, original package metadata tables and the old AES seed.
- The iOS client requests the verified private 19-entry metadata catalog and
  never embeds the original package UUID or SHA-256 mapping as Swift literals.
  A missing entry uses a non-matching sentinel, not a random package ID.
- License/device validation is performed on every protected package download.
  The server respects key revocation and expiration reported by the key API.
- The Supabase bridge only accepts read operations for approved slots;
  it rejects uploads and legacy archive access.
- Render-to-Supabase requests use Ed25519 signatures with **rotated keys**,
  fresh random nonces and a 90-second timestamp window. A durable PostgreSQL
  uniqueness ledger rejects replayed signed request bodies.
- Server APIs enforce bounded per-instance request quotas (IP and
  key/device). Raw license keys are never stored in these counters.
- Render's deployment check verifies all 14 active package objects in
  volatile memory; it does not stage package copies to filesystem.
  Production API endpoints require the private storage backend and fail
  closed if it is unavailable.
- The publicly executable SECURITY DEFINER routine `rls_auto_enable()`
  is no longer callable by `anon` or `authenticated`. The Supabase private
  Storage bucket remains nonpublic.

## Not yet certified / important constraints

1. **Apple App Attest:** requires a registered, developer-owned App ID,
   Team ID, appropriate provisioning profile and genuine code signing.
   Current Xcode product bundle identifier: `com.apple.mobile.MobileHouseArrest`.
   The current unsigned/re-signed distribution workflow must be reconciled
   with Apple's attestation requirements before enforcement. Implement and
   verify certificate-chain trust, challenge binding, RP ID, counter
   monotonicity, revocation and per-request assertions on Render. Never
   accept an unverified attestation blob as proof.
2. **Fleet-wide WAF and distributed rate limits:** current counters live per
   Render instance. Configure provider edge/WAF or a shared Redis-backed
   limiter before traffic scales to multiple replicas.
3. **Authenticity and tamper resistance of iOS IPA:** use a valid Apple code
   signature, reproducible verified builds, static binary audits and
   sanctioned runtime integrity checks. Never rely on obfuscation alone.
4. **iPhone functional tests:** a new IPA has not been compiled or tested
   in this review. Exercise key login, app relaunch, background App Intents,
   activate, restore, saved combination switches, expired/revoked keys,
   temporary network failure, and rollback on incompatible patches.
5. **Source-history exposure:** current Git branches are cleaned, but prior
   Git history and any previously distributed IPA cannot be made secret again.

### Server-only recovery

If Supabase is unavailable, package application must fail rather than fall
back to a bundled or local copy. Existing receipts may need to be restored
using their recorded originals. Do not erase receipt state due to a
temporary network outage.
