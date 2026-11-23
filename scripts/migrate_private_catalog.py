#!/usr/bin/env python3
"""One-time move of original .3105 UUID/hash mappings to private Storage.

Run only while the historical Swift mappings still exist. Every stored mapping
is validated against the actual private package before upload. Never copy
the resulting catalog back to Git or into the IPA.
"""
import hashlib
import json
import plistlib
import re
import uuid
from pathlib import Path

from services.greeg_3105_private.bridge import signed_request, download_private

APP_ID = "3105"
SWIFT = "ThreeOneOSFive/DRTBundledPatchService.swift"
SLOTS = (
    "head", "neck", "chest", "drag", "magic", "neck_antena",
    "body_antena", "drag_antena", "pablo", "mencho", "neblusa",
    "cuadros", "tocino", "gregg_personalizado"
)

def parse_catalog(root: Path) -> dict:
    source = (root / SWIFT).read_text(encoding="utf-8")
    enum = source.split("enum DRTBundledPatchSlot: String", 1)[1]
    case_section = enum.split("var updatedAssetName", 1)[0]
    case_to_slot = {name:raw.lower() for name,raw in re.findall(r'case\s+(\w+)\s*=\s*"([^"]+)"',case_section)}
    package = source.split("    var packageID: UUID {",1)[1].split("    var bundledSHA256: String {",1)[0]
    sha_src = source.split("    var bundledSHA256: String {",1)[1].split("\nenum DRTBundledPatchError:",1)[0]
    legacy_src = source.split("    var legacyPackageID: UUID? {",1)[1].split("    var assetName:",1)[0]
    package_map: dict[str,str] = {}
    sha_map: dict[str,str] = {}
    legacy: dict[str,str] = {}
    for name,digest in re.findall(r'case\s+\.(\w+):\s*return\s+"([a-f0-9]{64})"',sha_src):
        sha_map.setdefault(name,digest)
    for name,uid in re.findall(r'case\s+\.(\w+):\s*return UUID\(uuidString:\s*"([0-9A-Fa-f-]{36})"\)',package):
        package_map.setdefault(name,uid.upper())
    for name,uid in re.findall(r'case\s+\.(\w+):\s*return UUID\(uuidString:\s*"([0-9A-Fa-f-]{36})"\)',legacy_src):
        legacy[name]=uid.upper()
    for name,uid in re.findall(r'if self == \.(\w+) \{ return UUID\(uuidString:\s*"([0-9A-Fa-f-]{36})"\)',legacy_src):
        legacy[name]=uid.upper()
    output = {}
    for name,slot in case_to_slot.items():
        if slot not in SLOTS: continue
        digest=sha_map.get(name)
        uid=package_map.get(name)
        if not digest or not uid:
            raise ValueError("Required historical metadata is missing.")
        blob=download_private(APP_ID,slot)
        parsed=plistlib.loads(blob[len(b"3105PATCH\x00"):])
        real_id=str(uuid.UUID(str(parsed["packageID"]))).upper()
        if (hashlib.sha256(blob).hexdigest()!=digest or real_id!=uid):
            raise ValueError("Original catalog does not match private package bytes.")
        entry={"packageID":uid,"sha256":digest}
        if name in legacy:entry["legacyID"]=legacy[name]
        output[slot]=entry
    if len(output)!=len(SLOTS):
        raise ValueError(f"Incomplete private metadata catalog: {len(output)}.")
    return {"version":1,"app_id":APP_ID,"slots":output}

def upload(root:Path)->None:
    data=json.dumps(parse_catalog(root),sort_keys=True,separators=(",",":")).encode("utf-8")
    digest=hashlib.sha256(data).hexdigest()
    result=signed_request(APP_ID,"catalog_metadata","upload",data=data,sha256=digest)
    if result.json().get("sha256")!=digest or download_private(APP_ID,"catalog_metadata")!=data:
        raise ValueError("Private metadata verification failed.")
    print(f"Verified private runtime catalog for app {APP_ID}, 14 slots. No IDs logged.")

if __name__=="__main__":
    upload(Path("."))
