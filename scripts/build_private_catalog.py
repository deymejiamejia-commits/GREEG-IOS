#!/usr/bin/env python3
"""Generar el catalogo privado 3105 desde los paquetes de private_packages_3105.

Cada slot del catalogo privado declara la identidad real del paquete: el UUID
del sobre 3105PATCH y el SHA-256 de los bytes originales. El servicio entrega
esas identidades a la app para que valide cada descarga antes de activarla.

Los archivos "SIN ANTENA" son la variante NORMAL (la app las muestra como
HEAD NORMAL, NECK NORMAL, CHEST NORMAL y DRAG NORMAL) y los que no llevan ese
sufijo son la variante ANTENA. Lo mismo aplica a las etiquetas internas del
sobre: el servicio las clasifica con classify_native_package_variant.

Uso:
    python scripts/build_private_catalog.py
    python scripts/build_private_catalog.py --staging-dir /tmp/paquetes
    python scripts/upload_itunes_private_packages.py --app-id 3105 \
        --catalog private_patch_updates/catalog/catalog_metadata_v2.json \
        --packages-dir /tmp/paquetes
"""
from __future__ import annotations

import argparse
import hashlib
import json
import plistlib
import shutil
import uuid
from pathlib import Path

MAGIC = b"3105PATCH\x00"

# Manifiesto de interfaz que el cliente de Brújula espera en `ui_config`.
# Sin el, la app acepta el catalogo pero nunca rellena `catalogEntries`, y la
# seccion de hologramas se queda en 0 disponibles. Los campos opcionales
# (tabs, remotePages, components, artwork, labels) se omiten a proposito para
# que el cliente use sus valores por defecto y no cambie el aspecto.
# `accent` reproduce Neon.red (0.70, 0.30, 1.0) del cliente.
LUCIO_UI_CONFIG = {
    "version": 2,
    "revision": "brujula-lucio-catalogo-22",
    "labels": {},
    "accent": "B34DFF",
    "artwork": {},
}

# slot del catalogo -> (archivo de origen, nombre visible, categoria)
SLOT_SOURCES = {
    "head": ("AIM HEAD SIN ANTENA.3105", "AIM CABEZA", "control"),
    "head_antena": ("AIM HEAD.3105", "AIM CABEZA ANTENA", "control"),
    "neck": ("AIM CUELLO SIN ANTENA.3105", "AIM CUELLO", "control"),
    "neck_antena": ("AIM CUELLO.3105", "AIM CUELLO ANTENA", "control"),
    "chest": ("AIM PECHO SIN ANTENA.3105", "AIM PECHO", "control"),
    "body_antena": ("AIM PECHO.3105", "AIM PECHO ANTENA", "control"),
    "drag": ("AIM DRAG SIN ANTENA.3105", "AIM DRAG", "control"),
    "drag_antena": ("AIM DRAG.3105", "AIM DRAG ANTENA", "control"),
    "holo_calavera": ("HOLO CALAVERA.3105", "HOLO CALAVERA", "hologram"),
    "holo_fantasmas": ("Holo Fantasma.3105", "HOLO FANTASMA", "hologram"),
    "holo_fuego": ("HOLO FUEGO.3105", "HOLO FUEGO", "hologram"),
    "holo_hallowen": ("HOLO HALLOWEN.3105", "HOLO HALLOWEN", "hologram"),
    "holo_marihuana": ("Holo Marihuana.3105", "HOLO MARIHUANA", "hologram"),
    "holo_neblusa": ("HOLO NEBLUSA.3105", "HOLO NEBLUSA", "hologram"),
    "holo_morty": ("morty.3105", "HOLOGRAMA MORTY", "hologram"),
    "holo_bicho_raro": ("bicho_raro.3105", "HOLOGRAMA BICHO RARO", "hologram"),
    "holo_borde": ("BORDE LUCIO.3105", "HOLO BORDE LUCIO", "hologram"),
    "holo_plasmatic": ("HOLO PLASMATIC.3105", "HOLO PLASMATIC", "hologram"),
    "holo_relieve": ("HOLO RELIEVE.3105", "HOLO RELIEVE", "hologram"),
    "holo_sangre": ("HOLO SANGRE.3105", "HOLO SANGRE", "hologram"),
    "holo_tocino": ("HOLO TOCINO.3105", "HOLO TOCINO", "hologram"),
    "holo_verde": ("HOLO VERDE.3105", "HOLO VERDE", "hologram"),
}

# El gateway solo entrega estos slots; cualquier otro se descarta al validar.
ALLOWED_SLOTS = frozenset(SLOT_SOURCES)
LUCIO_REMOVED_HOLOGRAMS = frozenset({"holo_fantasmas", "holo_marihuana"})

# Los 8 paths AIM que el gateway exige en cualquier perfil.
BASE_REQUIRED_SLOTS = frozenset({
    "head", "head_antena", "neck", "neck_antena",
    "chest", "body_antena", "drag", "drag_antena",
})

# Perfil "three_holograms" del servicio dedicado CATAlGO DE ITUNES: los 8
# paths AIM y los 5 hologramas que ese servicio exige.
THREE_HOLOGRAM_SLOTS = frozenset({
    "holo_relieve", "holo_neblusa", "holo_tocino", "holo_marihuana", "holo_fantasmas",
})
BORDE_ASSET_COMMIT = "836089dbb042f7976ef4d35ca3c7f8ceabc2662b"
BORDE_ASSET_URL = (
    "https://raw.githubusercontent.com/deymejiamejia-commits/GREEG-IOS/"
    + BORDE_ASSET_COMMIT + "/LUCIO%20BORDE.PNG"
)


def read_identity(payload: bytes) -> tuple[str, str]:
    """Extrae el UUID del sobre 3105PATCH y el SHA-256 de los bytes."""
    if not payload.startswith(MAGIC):
        raise ValueError("Formato de paquete no soportado: falta la cabecera 3105PATCH")
    envelope = plistlib.loads(payload[len(MAGIC):])
    package_id = str(uuid.UUID(str(envelope["packageID"]))).upper()
    return package_id, hashlib.sha256(payload).hexdigest()


def build(root: Path, app_id: str, staging: Path | None, profile: str = "legacy") -> dict:
    source_dir = root / "private_packages_3105"
    slots: dict[str, dict] = {}
    for slot, (filename, display_name, category) in SLOT_SOURCES.items():
        origin = source_dir / filename
        if not origin.is_file():
            raise FileNotFoundError("Falta el paquete: " + str(origin))
        payload = origin.read_bytes()
        package_id, digest = read_identity(payload)
        slots[slot] = {
            "packageID": package_id,
            "sha256": digest,
            "displayName": display_name,
            "category": category,
            "enabled": True,
            "deleted": False,
            "generation": 1,
            "source_filename": filename,
            "size_bytes": len(payload),
        }
    missing = ALLOWED_SLOTS - set(slots)
    if missing:
        raise ValueError("Faltan slots obligatorios: " + ", ".join(sorted(missing)))
    catalog = {"app_id": app_id, "version": 2, "slots": slots}
    if app_id == "LUCIO":
        catalog["slots"] = {
            slot: entry for slot, entry in slots.items()
            if slot not in LUCIO_REMOVED_HOLOGRAMS
        }
        catalog["ui_config"] = json.dumps(LUCIO_UI_CONFIG, separators=(",", ":"))
    if profile == "three_holograms":
        catalog["slots"] = {
            slot: entry for slot, entry in catalog["slots"].items()
            if slot in THREE_HOLOGRAM_SLOTS or slot in BASE_REQUIRED_SLOTS
        }
        catalog["remote_assets"] = {"holo_image_borde": {"url": BORDE_ASSET_URL}}
    if staging is not None:
        staging.mkdir(parents=True, exist_ok=True)
        for slot, entry in catalog["slots"].items():
            shutil.copy2(source_dir / entry["source_filename"],
                         staging / f"{slot}.{app_id}")
    return catalog


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app-id", default="3105", choices=("3105", "3106", "LUCIO"))
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--output", type=Path, default=None)
    parser.add_argument("--staging-dir", type=Path, default=None,
                        help="Carpeta donde escribir <slot>.3105 para el uploader.")
    parser.add_argument("--profile", choices=("legacy", "three_holograms"),
                        default="legacy",
                        help="Perfil de slots del servicio destino.")
    args = parser.parse_args()
    root = args.root.resolve()
    output = args.output or (root / "private_patch_updates/catalog/catalog_metadata_v2.json")
    catalog = build(root, args.app_id, args.staging_dir, args.profile)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(catalog, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"Catalogo {args.app_id}: {len(catalog['slots'])} slots -> {output}")
    if args.staging_dir:
        print(f"Paquetes preparados en {args.staging_dir}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
