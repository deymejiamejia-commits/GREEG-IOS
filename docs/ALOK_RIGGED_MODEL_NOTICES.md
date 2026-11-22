# VM EXTERNAL — External model and renderer attributions

## Rigged Alok GLB

Source: https://github.com/iamdinhduchuy/3d-free-fire
Original file: Alok/Alok_Default_Lobby.glb
Pinned upstream commit: 7fda93bc90579a6e15afee0f0a71b6b6fe293659
SHA-256: 9772614ac30a1e3f5768c82e884b38a55fbda7073b6882c9a7e3974513960fce
Size: 1798008 bytes

The upstream repository includes the following license:

MIT License

Copyright (c) 2026 iamdinhduchuy

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

**Rights caveat:** Repository licensing is not proof of ownership or permission
to distribute the underlying Free Fire character likeness, meshes and textures.
These may remain proprietary to Garena and other rights holders. Verify
authorization and platform policies before distributing the IPA.

## GLTFSceneKit

Repository: https://github.com/magicien/GLTFSceneKit
Pinned revision: a9587ec5c6515ee7d036533fdd909815a9a718ef
Imported as a Swift Package to display glTF/GLB rigged models in SceneKit.

## Integration

- `scripts/package_alok_rigged.sh` fetches the **pinned** upstream GLB at build
  time, validates its SHA-256 and packages `VMAlokRigged.glb` inside the app.
- When packaged data is unavailable, `VMAlokRiggedLoader` first checks the
  previously verified local cache, then optionally downloads that same pinned
  file and checks its SHA-256 before use.
- If the rig cannot load, the current OBJ/SceneKit viewer is not replaced.
- Alok's rig is a **base avatar only**. This integration does not implement the
  full set of wearable shirts, trousers, shoes and cosmetics returned by UID.
- The build and device result must be verified on macOS/Xcode/iPhone. No
  availability guarantee for upstream resources or third-party SDKs.
