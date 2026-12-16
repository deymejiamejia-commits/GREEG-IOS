"""Assemble image-derived garment meshes into an approximate avatar."""
import json
import struct
import re
from pathlib import Path

def assemble(root: Path, items: list) -> bytes:
    out = {"asset":{"version":"2.0","generator":"3105 avatar preview"},
           "scene":0,"scenes":[{"nodes":[]}],"nodes":[],"meshes":[],
           "materials":[],"textures":[],"images":[],"samplers":[],
           "accessors":[],"bufferViews":[],"buffers":[{"byteLength":0}]}
    binary = bytearray()
    slots = {"head":(1.55,.43),"face":(1.45,.32),"torso":(.95,.85),
             "legs":(.35,.75),"feet":(-.08,.40)}
    for i,item in enumerate(items[:20]):
        ident = str(item["id"])
        if not re.fullmatch(r"[0-9]{9}",ident):
            continue
        path = root / (ident + ".glb")
        if not path.is_file():
            continue
        raw = path.read_bytes()
        magic,version,length = struct.unpack_from("<4sII",raw)
        if magic != b"glTF" or version != 2 or length != len(raw):
            raise ValueError("Invalid GLB")
        n,t = struct.unpack_from("<II",raw,12)
        if t != 0x4e4f534a:
            raise ValueError("Invalid JSON chunk")
        doc = json.loads(raw[20:20+n])
        size,kind = struct.unpack_from("<II",raw,20+n)
        if kind != 0x004e4942 or len(doc.get("buffers",[])) != 1:
            raise ValueError("Unsupported GLB buffer")
        if doc.get("extensionsRequired"):
            raise ValueError("Unsupported GLB extension")
        offsets = {k:len(out[k]) for k in ("nodes","meshes","materials","textures","images","samplers","accessors","bufferViews")}
        binary.extend(b"\0" * (-len(binary)%4))
        base = len(binary)
        binary.extend(raw[28+n:28+n+size])
        def shift(obj,key,kind):
            if key in obj:
                obj[key] += offsets[kind]
        for v in doc.get("bufferViews",[]):
            v["byteOffset"] = base + v.get("byteOffset",0)
            v["buffer"] = 0
        for a in doc.get("accessors",[]):
            shift(a,"bufferView","bufferViews")
            if "sparse" in a:
                for k in ("indices","values"):
                    shift(a["sparse"][k],"bufferView","bufferViews")
        for im in doc.get("images",[]):
            if "uri" in im:
                raise ValueError("External image unsupported")
            shift(im,"bufferView","bufferViews")
        for tex in doc.get("textures",[]):
            shift(tex,"source","images")
            shift(tex,"sampler","samplers")
        for mat in doc.get("materials",[]):
            for obj in (mat,mat.get("pbrMetallicRoughness",{})):
                for key,val in obj.items():
                    if key.endswith("Texture") and isinstance(val,dict):
                        shift(val,"index","textures")
        for mesh in doc.get("meshes",[]):
            for prim in mesh["primitives"]:
                shift(prim,"indices","accessors")
                shift(prim,"material","materials")
                for key in prim["attributes"]:
                    prim["attributes"][key] += offsets["accessors"]
        y,s = slots.get(item.get("slot"),(1.0,.35))
        for node in doc.get("nodes",[]):
            shift(node,"mesh","meshes")
            if "children" in node:
                node["children"] = [v+offsets["nodes"] for v in node["children"]]
        for k in offsets:
            out[k].extend(doc.get(k,[]))
        roots = doc["scenes"][doc.get("scene",0)]["nodes"]
        out["scenes"][0]["nodes"].append(len(out["nodes"]))
        out["nodes"].append({"name":ident,"children":[v+offsets["nodes"] for v in roots],
                             "translation":[0,y,i*.025],"scale":[s,s,s]})
    if not out["meshes"]:
        raise ValueError("No available garments")
    binary.extend(b"\0" * (-len(binary)%4))
    out["buffers"][0]["byteLength"] = len(binary)
    data = json.dumps(out,separators=(",",":")).encode()
    data += b" " * (-len(data)%4)
    return (struct.pack("<4sII",b"glTF",2,28+len(data)+len(binary))
            +struct.pack("<II",len(data),0x4e4f534a)+data
            +struct.pack("<II",len(binary),0x004e4942)+binary)
