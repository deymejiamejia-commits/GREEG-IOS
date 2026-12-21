# Released build integrity

The license key alone never unlocks the protected packages. The server
delivers them only to the released build, bound to the device.

## How it works

1. The app hashes its own code at runtime: the \`__TEXT\` segment of the main
   executable and of every embedded framework, dylib and app extension, plus the
   Info.plist. See \`ThreeOneOSFive/helpers/AppBuildIntegrity.swift\`.
2. That digest travels in the attestation body (\`app_digest\`), which is
   signed with the device Secure Enclave key, so it cannot be changed in
   transit. See \`ThreeOneOSFive/DRTClientAttestation.swift\`.
3. The server compares it with the digest published for the released build
   (\`ITUNES_STORE_RELEASED_DIGESTS\`) and refuses the request when it does
   not match. See \`services/greeg_3105_private/main.py\`.
4. The CI computes the same digest with \`scripts/app_build_digest.py\` and
   publishes it as \`app_build_digest.txt\` next to the IPA.

Only the \`__TEXT\` segment is hashed: a legitimate re-sign rewrites the code
signature, never the instructions, so the digest survives signing and stays
valid for a store signed build.

## Turning it on

Set the digest of the released build on the delivery service:

\`\`\`bash
ITUNES_STORE_RELEASED_DIGESTS='{"3105":"<digest>"}'
\`\`\`

The digest is printed by the CI as \`APP_BUILD_DIGEST=...\` and stored in
\`build/ios/ipa/app_build_digest.txt\`. When the app id is missing from the
map the check is skipped and logged, so the release is never blocked by a
missing configuration.

## What this does and does not protect

Protected already before this change:

- The private packages live only on the server. They are encrypted to the
  device Secure Enclave key (ECDH + HKDF + AES-GCM), so a stolen key on another
  device decrypts nothing.
- The license is validated server side on every request and is bound to the
  registered device key.
- The CI removes the local private packages from the bundle before packaging.

This change adds: the server no longer serves the protected packages to an app
whose code is not the released code.

Honest limit: the digest is a claim made by the app. An attacker who patches
the app can report the expected digest, because the check is inside the same
binary. It stops repackaging, lazy patching and cracked IPA redistribution, and
it makes the next step expensive, but on its own it is a speed bump.

The only check the server can make independently is Apple App Attest, where
Apple validates the app and the environment. With that in place, a patched or
re-signed app fails at Apple, and the key never matters.
