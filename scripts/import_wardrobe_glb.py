"""Import reviewed, aligned GLB clothing pieces into the Render static wardrobe.

Usage: python scripts/import_wardrobe_glb.py pieces.zip --reviewed
Each GLB must be named with its nine-digit item ID, optionally followed by -M/-F.
The operator reviews alignment and orientation in the viewer before --reviewed.
"""
import argparse
import json
from pathlib import Path
import re
import struct
import zipfile

ROOT = Path(__file__).resolve().parents[1] / 'avatar-lab'
ID = re.compile(r'([0-9]{9})(?:-[MF])?\.glb$', re.I)


def inspect(blob):
    if len(blob) < 28 or blob[:4] != b'glTF' or struct.unpack_from('<I', blob, 4)[0] != 2:
        raise ValueError('GLB 2.0 inválido')
    if struct.unpack_from('<I', blob, 8)[0] != len(blob):
        raise ValueError('Longitud GLB inválida')
    size, kind = struct.unpack_from('<I4s', blob, 12)
    if kind != b'JSON' or 20 + size > len(blob):
        raise ValueError('JSON GLB inválido')
    scene = json.loads(blob[20:20 + size])
    if not scene.get('meshes') or not scene.get('nodes') or not scene.get('images'):
        raise ValueError('Faltan mallas, nodos o texturas')
    if any('uri' in entry for entry in scene.get('buffers', []) + scene['images']):
        raise ValueError('Hay recursos externos al GLB')
    if not all('bufferView' in image for image in scene['images']):
        raise ValueError('Texturas sin datos integrados')
    if not any('TEXCOORD_0' in primitive.get('attributes', {})
               for mesh in scene['meshes'] for primitive in mesh.get('primitives', [])):
        raise ValueError('La malla no contiene coordenadas UV')
    return len(scene['meshes']), len(scene['images'])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('archive', type=Path)
    parser.add_argument('--reviewed', action='store_true', help='confirmar revisión visual de posición y orientación')
    args = parser.parse_args()
    valid_ids = {item[0] for item in json.loads((ROOT / 'ropa.json').read_text())}
    current = json.loads((ROOT / 'ready.json').read_text())
    changes = {}
    with zipfile.ZipFile(args.archive) as archive:
        for name in archive.namelist():
            match = ID.fullmatch(Path(name).name)
            if not match:
                continue
            item_id = match.group(1)
            if item_id not in valid_ids:
                raise ValueError(f'{item_id} no está en el inventario')
            if item_id in changes:
                raise ValueError(f'{item_id} aparece más de una vez')
            blob = archive.read(name)
            meshes, images = inspect(blob)
            print(f'{item_id}  {meshes} mallas  {images} texturas')
            changes[item_id] = blob
    if not changes:
        raise ValueError('El ZIP no contiene archivos ID.glb')
    if not args.reviewed:
        print(f'{len(changes)} piezas válidas. Revisa frente, espalda y ajuste antes de publicar con --reviewed.')
        return
    parts = ROOT / 'parts'
    parts.mkdir(exist_ok=True)
    for item_id, blob in changes.items():
        (parts / f'{item_id}.glb').write_bytes(blob)
        current[item_id] = item_id
    (ROOT / 'ready.json').write_text(json.dumps(current, sort_keys=True, indent=2) + '\n')
    pending_file = ROOT / 'pendientes.json'
    if pending_file.exists():
        pending = json.loads(pending_file.read_text())
        pending = [row for row in pending if row[0] not in changes]
        pending_file.write_text(json.dumps(pending, ensure_ascii=False) + '\n')
        (ROOT / 'catalog-status.json').write_text(json.dumps({
            'total': 9354, 'available': 9354 - len(pending),
            'pending': len(pending), 'uploaded_glb': len(current)
        }, indent=2) + '\n')
    print(f'{len(changes)} piezas incorporadas. Confirma el visor y publica la rama avatar-3d-lab.')


if __name__ == '__main__':
    main()
