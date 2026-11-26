# 3105 protected IPA hardening status

This branch is a security proposal only. It does not deploy or modify Render production.

## Enforced by the protected build

- Private patch datasets with the configured `DRT...` prefixes are removed from the disposable CI checkout before Xcode compiles the app.
- The legacy client-side vault key is replaced with a disabled placeholder and legacy game target paths are cleared.
- The unused `VMOutfitCatalog.dataset` and the `AlokModel/catalogo_ropa.json` catalog are excluded. The build refuses to remove them if a Swift source still references them.
- Unused Gregg skin texture variants are excluded, with a source-reference guard.
- Descriptive identifiers for the character mesh, active texture atlases and hologram preview asset catalogs are renamed only in the disposable Release checkout.
- The compiled IPA audit rejects server-secret markers, loose patch files, private catalog markers, known game target paths and old descriptive asset identifiers.

These are minimization controls. Renaming an asset does not encrypt its bytes.

## Backend gates

Every `/api/v1/*` request now requires `VM_DISTRIBUTED_QUOTA_ENABLED=1`. If the shared quota system is disabled, missing, or unreachable, the API refuses the request instead of silently using only an instance-local limit. Package downloads also require an explicit, non-empty `allowed_slots` list from the trusted license validator.

Before merging or deploying this branch, configure and verify these server-side settings without exposing their values:

- `VM_DISTRIBUTED_QUOTA_ENABLED=1`
- `VM_SECURITY_HASH_PEPPER` with at least 32 bytes of high-entropy secret material
- `VM_PRIVATE_STORAGE_BACKEND=bridge`
- `VM_PRIVATE_STORAGE_BRIDGE_URL` using HTTPS
- `VM_PRIVATE_STORAGE_SIGNING_SEED_B64` containing the server-only Ed25519 signing seed
- `VM_SECURITY_AUDIT_ENABLED=1` for pseudonymous audit events

Do not merge if the quota bridge is not ready: protected API calls will intentionally return 503.

## Remaining extraction risk

The actual visual bytes for UI previews and the 3D character model/textures are still required by current screens and remain in the app bundle. Their descriptive asset names are minimized in the protected build, but anyone with the IPA can still extract those bytes. A later migration must move those resources to authenticated private storage, use short-lived device-bound download authorization and verify integrity before rendering. Do not describe the current IPA as containing no character or hologram imagery.

A resource delivered to a device can still be captured at runtime on a compromised device. Server authorization, device attestation, rate limits, watermarking where appropriate, and revocation reduce exposure; they cannot make displayed pixels impossible to copy.

## Validation

The protected IPA workflow and regression tests are configured on this branch. GitHub Actions currently reports jobs ending before any workflow steps are recorded, so the tests and actual IPA build are not yet verified. Do not merge until a real CI run completes and the resulting IPA is independently inspected.
