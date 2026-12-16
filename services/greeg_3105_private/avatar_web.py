import os
import re
import secrets
import asyncio
import httpx

from pathlib import Path
from fastapi import APIRouter, HTTPException, Header
from fastapi.responses import HTMLResponse, Response
from pydantic import BaseModel

from .avatar_catalog import resolve_outfit, load_names
from .avatar_assembler import assemble

router = APIRouter()


class AvatarRequest(BaseModel):
    uid: str
    region: str


@router.post("/avatar/model")
async def avatar_model(
    request: AvatarRequest,
    x_avatar_token: str = Header(default="")
):
    token = os.environ.get("AVATAR_WEB_TOKEN", "")

    if not token or not secrets.compare_digest(
        x_avatar_token.encode(), token.encode()
    ):
        raise HTTPException(403, "Acceso no autorizado")

    if not re.fullmatch(r"[0-9]{5,15}", request.uid):
        raise HTTPException(400, "UID incorrecto")

    if request.region not in ("br", "sg", "ind"):
        raise HTTPException(400, "Region incorrecta")

    key = os.environ.get("FREEFIRE_API_KEY", "").strip()

    if not key:
        raise HTTPException(503, "API no configurada")

    try:
        async with httpx.AsyncClient(timeout=20) as client:
            r = await client.get(
                "https://developers.freefirecommunity.com/api/v1/info",
                params={
                    "uid": request.uid,
                    "region": request.region
                },
                headers={
                    "x-api-key": key,
                    "User-Agent": "ITunesStoreApp/1.0",
                    "Accept": "application/json, image/*"
                }
            )

        if r.status_code != 200:
            raise HTTPException(502, "Consulta no disponible")

        info = r.json()
        root = Path(os.environ["AVATAR_ASSET_ROOT"])
        names = load_names(
            Path(os.environ["AVATAR_NAMES_PATH"])
        )

        outfit = resolve_outfit(info, names, root)

        data = await asyncio.to_thread(
            assemble, root, outfit["items"]
        )

    except HTTPException:
        raise
    except (OSError, ValueError, KeyError, httpx.HTTPError):
        raise HTTPException(502, "No se pudo generar el modelo")

    missing = [
        item["id"]
        for item in outfit["items"]
        if not item["available"]
    ]

    return Response(
        data,
        media_type="model/gltf-binary",
        headers={
            "Cache-Control": "no-store",
            "X-Missing-Items": ",".join(missing),
            "Content-Disposition":
                f'attachment; filename="avatar_{request.uid}.glb"'
        }
    )


@router.get("/avatar", response_class=HTMLResponse)
async def avatar_page():
    return """
<!DOCTYPE html>
<html lang="es">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>ITUNES STORE 3105 - Avatar</title>

<script type="module"
src="https://ajax.googleapis.com/ajax/libs/model-viewer/4.0.0/model-viewer.min.js">
</script>

<style>
* {box-sizing:border-box}
body {
    background:#090b12;
    color:white;
    font-family:Arial,sans-serif;
    margin:0;
    padding:24px;
}
main {
    max-width:850px;
    margin:auto;
}
h1 {color:#ad92ff}
input,select,button {
    padding:14px;
    border:1px solid #383848;
    border-radius:10px;
    background:#181b28;
    color:white;
    font-size:16px;
    width:100%;
    margin-bottom:12px;
}
button {
    background:#7047eb;
    cursor:pointer;
}
button:disabled {opacity:.5}
model-viewer {
    width:100%;
    height:500px;
    background:#141722;
    border-radius:18px;
}
#status {
    padding:12px 0;
    color:#ccc;
    overflow-wrap:anywhere;
}
a {color:#ad92ff}
</style>
</head>

<body>
<main>
<h1>ITUNES STORE 3105</h1>
<p>FREE FIRE AVATAR VIEWER</p>

<input id="uid" placeholder="Introduce UID"
inputmode="numeric" maxlength="15">

<select id="region">
<option value="br">US / BR / LATAM</option>
<option value="sg">Asia</option>
<option value="ind">India</option>
</select>

<input id="token" type="password"
placeholder="Contraseña del visor">

<button id="search">Generar personaje</button>

<div id="status"></div>

<model-viewer id="viewer"
camera-controls
auto-rotate
shadow-intensity="1">
</model-viewer>

<p><a id="download" hidden>Descargar GLB</a></p>
<p>Representación aproximada basada en imágenes.</p>

</main>

<script>
let modelUrl = null;

document.getElementById("search").onclick = async () => {
    const uid = document.getElementById("uid").value.trim();
    const region = document.getElementById("region").value;
    const token = document.getElementById("token").value;
    const status = document.getElementById("status");
    const button = document.getElementById("search");
    const viewer = document.getElementById("viewer");
    const download = document.getElementById("download");

    button.disabled = true;
    download.hidden = true;
    viewer.removeAttribute("src");
    status.textContent = "Consultando y generando personaje...";

    if (modelUrl) {
        URL.revokeObjectURL(modelUrl);
        modelUrl = null;
    }

    try {
        const response = await fetch("/avatar/model", {
            method: "POST",
            headers: {
                "Content-Type": "application/json",
                "X-Avatar-Token": token
            },
            body: JSON.stringify({uid, region})
        });

        if (!response.ok) {
            const error = await response.json();
            throw new Error(
                typeof error.detail === "string"
                    ? error.detail : "Consulta incorrecta"
            );
        }

        const missing = response.headers.get("X-Missing-Items");
        const blob = await response.blob();

        modelUrl = URL.createObjectURL(blob);

        viewer.src = modelUrl;
        download.href = modelUrl;
        download.download = "avatar_" + uid + ".glb";
        download.hidden = false;

        status.textContent = missing
            ? "Modelo parcial. Prendas faltantes: " + missing
            : "Personaje generado correctamente.";

    } catch (error) {
        status.textContent = error.message;
    } finally {
        button.disabled = false;
    }
};
</script>
</body>
</html>
"""
