#!/usr/bin/env python3
"""Compile the App Attest bridge and attach its assertion to the request."""
import pathlib

# 1) Xcode project
PBX = pathlib.Path("ThreeOneOSFive.xcodeproj/project.pbxproj")
text = PBX.read_text(encoding="utf-8")
if "HD200001" not in text:
    text = text.replace(
        "/* Begin PBXBuildFile section */" + chr(10),
        "/* Begin PBXBuildFile section */" + chr(10)
        + chr(9) * 2 + "HD200001 /* AppAttestBridge.swift in Sources */ = {isa = PBXBuildFile; fileRef = HD200002; };" + chr(10),
        1)
    text = text.replace(
        "/* Begin PBXFileReference section */" + chr(10),
        "/* Begin PBXFileReference section */" + chr(10)
        + chr(9) * 2 + "HD200002 /* AppAttestBridge.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = AppAttestBridge.swift; sourceTree = \"<group>\"; };" + chr(10),
        1)
    text = text.replace(
        chr(9) * 4 + "HD100002 /* AppBuildIntegrity.swift */," + chr(10),
        chr(9) * 4 + "HD100002 /* AppBuildIntegrity.swift */," + chr(10)
        + chr(9) * 4 + "HD200002 /* AppAttestBridge.swift */," + chr(10),
        1)
    text = text.replace(
        chr(9) * 4 + "HD000001," + chr(10),
        chr(9) * 4 + "HD000001," + chr(10) + chr(9) * 4 + "HD200001," + chr(10),
        1)
    PBX.write_text(text, encoding="utf-8")
    print("pbxproj: AppAttestBridge.swift anadido al target")

# 2) The attestation proof carries the App Attest assertion.
CLIENT = pathlib.Path("ThreeOneOSFive/DRTClientAttestation.swift")
text = CLIENT.read_text(encoding="utf-8")

OLD = """        var payload = base
        payload["attestation"] = [
            "crypto_version": 2,
            "key_id": current.keyID,
            "challenge_id": requestChallenge.id,
            "challenge": requestChallenge.token,
            "request_scope": scope,
            "body_sha256": bodyHash,
            "sent_at_ms": sentAt,
            "client_signature": signature,
        ] as [String: Any]"""

NEW = """        var payload = base
        var proof: [String: Any] = [
            "crypto_version": 2,
            "key_id": current.keyID,
            "challenge_id": requestChallenge.id,
            "challenge": requestChallenge.token,
            "request_scope": scope,
            "body_sha256": bodyHash,
            "sent_at_ms": sentAt,
            "client_signature": signature,
        ]
        // Apple App Attest: the server validates this assertion with Apple, so
        // it learns whether the app is the released one from Apple and not
        // from the app. The assertion covers the request body hash.
        if let assertion = AppAttestBridge.assertion(clientDataHash: bodyHash),
           let keyIdentifier = AppAttestBridge.keyIdentifier {
            proof["appattest_assertion"] = assertion
            proof["appattest_key_id"] = keyIdentifier
        }
        payload["attestation"] = proof"""

if OLD not in text:
    raise SystemExit("no se encontro el bloque de la prueba")
text = text.replace(OLD, NEW, 1)
CLIENT.write_text(text, encoding="utf-8")
print("cliente: asercion de App Attest anadida a la prueba")
