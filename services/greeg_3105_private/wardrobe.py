"""Build original stylized outfit proxies from a local names export."""
import argparse
import json
import re
import unicodedata
from pathlib import Path

import numpy as np
import trimesh

DARK = "192339"
STEEL = "445573"
LIGHT = "e0edfa"
GLOW = "35f5dd"
COLORS = dict(rojo="d83744", azul="245edb", verde="139466", negro="20202c",
              blanco=LIGHT, amarillo="ffca22", morado="7943cc", rosa="f76394",
              naranja="ff721d", dorado="dea43e", gris="8190a4")
TYPES = {
    "jacket": "chaqueta|chamarra|abrigo|jacket|sudadera",
    "shirt": "camiseta|camisa|playera|remera|shirt|top",
    "pants": "pantalon|pantalones|jeans|pants",
    "boots": "botas|boots",
    "shoes": "zapatos|zapatillas|tenis|shoes|sneakers",
    "cap": "gorra|cap",
    "mask": "mascara|mascarilla|mask",
    "glasses": "gafas|lentes|glasses",
}


def build(kind, color="3264ad"):
    parts = []

    def add(mesh, paint):
        mesh.visual.vertex_colors = list(bytes.fromhex(paint)) + [255]
        parts.append(mesh)

    def shape(paint, *rings):
        # Each horizontal ellipse has its own center and radii, in centimeters.
        vertices, faces = [], []
        n = 24
        for i, (y, x, z, w, d) in enumerate(rings):
            for j in range(n):
                a = j * np.pi * 2 / n
                vertices.append([x+w*np.cos(a), y, z+d*np.sin(a)])
                if i:
                    u, v = (i-1)*n+j, (i-1)*n+(j+1)%n
                    faces.extend([[u, u+n, v], [v, u+n, v+n]])
        k = (len(rings)-1)*n
        for j in range(1, n-1):
            faces.extend([[0, j, j+1], [k, k+j+1, k+j]])
        add(trimesh.Trimesh(np.array(vertices)/100, faces, process=False), paint)

    def bar(paint, x, y, z, w, h, d, angle=0):
        mesh = trimesh.creation.box(np.array([w,h,d])/100)
        mesh.apply_transform(trimesh.transformations.rotation_matrix(angle, [0,0,1]))
        mesh.apply_translation(np.array([x,y,z])/100)
        add(mesh, paint)

    if kind == "body":
        shape(DARK, (84,0,0,15,10),(100,0,0,14,9),(131,0,0,21,11),
              (143,0,0,19,9),(147,0,0,6,6),(155,0,0,6,6))
        shape(STEEL,(149,0,3,5,6),(156,0,1,9,10),(169,0,0,10,10),
              (175,0,0,8,8),(178,0,0,3,4))
        bar(DARK,0,164,9,17,5,3)
        for s in (-1,1):
            bar(GLOW,4*s,164,10.6,5,1,1,s*.12)
            shape(STEEL,(75,33*s,3,3,4),(82,33*s,2,5,5),(90,32*s,1,4,4),
                  (109,29*s,0,6,6),(136,22*s,0,7,7),(142,20*s,0,4,5))
            shape(DARK,(5,12*s,0,4,5),(35,11*s,0,6,7),(49,11*s,0,6,6),
                  (79,9*s,0,8,9),(94,8*s,0,8,9))
            shape(STEEL,(1,12*s,4,5,10),(6,12*s,4,5,10),(10,12*s,0,5,6))
    elif kind in ("shirt","jacket"):
        jacket = kind == "jacket"
        shape(color,(92,0,0,18,12),(107,0,0,16,11),(131,0,0,23,13),
              (143,0,0,22,11),(148,0,0,8,8))
        shape(DARK,(91,0,0,18.5,12.5),(95,0,0,18.5,12.5))
        if jacket:
            shape(color,(143,0,-4,14,12),(153,0,-5,12,11))
            bar(LIGHT,0,118,12.7,1,46,1)
        for s in (-1,1):
            sleeve = [(90,32*s,1,5,6),(110,29*s,0,8,8)] if jacket else []
            shape(color,*sleeve,(122,26*s,0,8,9),(138,22*s,0,9,9),(144,20*s,0,4,6))
            bar(LIGHT,8*s,132,12.5,14,2,1,s*.42)
            bar(GLOW,6*s,128,13,10,1,1,s*.42)
    elif kind == "pants":
        shape(color,(81,0,0,17,11),(94,0,0,17,11))
        for s in (-1,1):
            shape(color,(10,12*s,0,6,7),(42,11*s,0,8,8),(50,11*s,0,7,8),
                  (77,10*s,0,10,11),(89,9*s,0,9,10))
            bar(DARK,17*s,71,2,6,14,12)
            bar(LIGHT,17*s,75,8.2,5,1,1)
            bar(STEEL,11*s,49,8,10,10,2)
    elif kind in ("shoes","boots"):
        for s in (-1,1):
            x = 12*s
            shape(LIGHT,(0,x,5,7,12),(3,x,5,7,12))
            shape(color,(3,x,5,7,12),(8,x,5,7,12),(12,x,0,7,8),
                  (23 if kind=="boots" else 14,x,0,8,9))
            for y in (9,11):
                bar(DARK,x,y,12 if y==9 else 10,8,1,3)
    elif kind == "cap":
        shape(color,(169,0,0,11,12),(176,0,0,10,11),(180,0,0,5,5))
        shape(color,(168,0,11,11,8),(170,0,11,11,8))
    elif kind == "mask":
        shape(color,(150,0,8,5,5),(159,0,8,10,6),(161,0,8,9,5))
        for x in (-3,0,3):
            bar(DARK,x,157,13.8,1,4,1)
    elif kind == "glasses":
        bar(color,0,164,12,19,5,2)
        bar(GLOW,0,165,13.1,17,1,.4)
    else:
        raise ValueError(kind)
    return trimesh.util.concatenate(parts).export(file_type="glb")


def entries(data):
    if isinstance(data, list):
        for child in data:
            yield from entries(child)
    elif isinstance(data, dict):
        fields = {k.lower().replace("_", ""): v for k, v in data.items()}
        key = fields.get("id", fields.get("itemid"))
        name = fields.get("nombre", fields.get("name", fields.get("itemname")))
        if key is not None and isinstance(name, str):
            yield str(key), name
            return
        for key, value in data.items():
            if key.isdecimal() and isinstance(value, str):
                yield key, value
            elif key.isdecimal() and isinstance(value, dict):
                yield from entries(dict(value, id=key))
            elif isinstance(value, (list, dict)):
                yield from entries(value)


def catalog(data, folder):
    names = {}
    for key, name in entries(data):
        if re.fullmatch("[1-9][0-9]{0,11}", key):
            names.setdefault(key, set()).add(name)
    if not names:
        raise ValueError("No se encontraron pares ID y nombre")
    folder.mkdir(parents=True, exist_ok=False)
    (folder / "body.glb").write_bytes(build("body"))
    cache, report = {}, {}
    for key, values in names.items():
        name = " / ".join(sorted(values))
        text = unicodedata.normalize("NFKD", name.lower()).encode("ascii","ignore").decode()
        words = set(re.findall("[a-z]+", text))
        types = [t for t, pattern in TYPES.items() if words.intersection(pattern.split("|"))]
        if len(values) != 1 or len(types) != 1 or words.intersection({"pack","paquete","bundle","caja"}):
            report[key] = dict(nombre=name, estado="revisar")
            continue
        color = next((v for k,v in COLORS.items() if k in words or
                      (k.endswith("o") and k[:-1]+"a" in words)), "3264ad")
        variant = types[0], color
        if variant not in cache:
            cache[variant] = build(*variant)
        (folder / f"{key}.glb").write_bytes(cache[variant])
        report[key] = dict(nombre=name, estado="aproximado", tipo=types[0], color=color)
    (folder / "catalog.json").write_text(json.dumps(report, ensure_ascii=False, indent=2))
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path)
    parser.add_argument("folder", type=Path)
    args = parser.parse_args()
    results = catalog(json.loads(args.source.read_text(encoding="utf-8-sig")), args.folder)
    print(sum(r["estado"] == "aproximado" for r in results.values()), "de", len(results))
