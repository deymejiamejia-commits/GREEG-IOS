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
   publishes it as \`app_build_digest.txt\` next to the IPA. The script reads the
   Mach-O header itself, so it needs no third-party package on the build
   machine, and it runs once the \`Info.plist\` is the definitive one: the digest
   covers that file, so computing it earlier would publish a value that the
   installed app can never reproduce.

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
## App Attest: the check the app cannot fake

The digest above is still a claim made by the app, so a patched app can report
the expected value. App Attest removes that possibility: the server asks
Apple whether the assertion comes from the genuine app, and only Apple can
answer it. A patched or re-signed app fails there, so the license key never
matters on its own.

What the implementation does:

- The app keeps an App Attest key in the Secure Enclave
  (`ThreeOneOSFive/helpers/AppAttestBridge.swift`).
- Every attested request carries an assertion over the request body hash, so
  the assertion is bound to exactly what is being asked for.
- The first request also carries the attestation, so the server can register
  the key with Apple (`services/greeg_3105_private/app_attest.py`).
- The server validates the assertion with Apple on every protected request.
  While the service is not configured, or while `APP_ATTEST_REQUIRED` is not
  "1", the check is logged and skipped, so nothing breaks until it is on.

### What you have to do (Apple side)

1. In the Apple Developer portal, enable the **App Attest** capability for the
   App ID of the bundle identifier the app ships with.
2. Create an **App Attest** key and download the `.p8` file. It is shown
   once and cannot be downloaded again, so store it somewhere safe.
3. Configure the delivery service:

```bash
APP_ATTEST_TEAM_ID=<team id>
APP_ATTEST_KEY_ID=<key id>
APP_ATTEST_PRIVATE_KEY=<the .p8 key, PEM>
APP_ATTEST_APP_ID=<bundle identifier>
APP_ATTEST_REQUIRED=1
```

4. Rebuild and sign the app with a profile that has the App Attest
   entitlement. Until then the app keeps working without the assertion.

With this in place the protected packages are only delivered to the genuine
app on a registered device, and a valid license key on its own is not enough.

## Honest limit

No client app can be 100% uncrackable. With App Attest the server stops
trusting the app, which removes the cheap attacks (repackaging, patching the
license check, sharing a cracked IPA). A determined attacker with the device
still owns the runtime. The protected content is therefore kept on the server
and delivered encrypted to the device key, and the parts that must never be
extracted should not be in the bundle at all.
