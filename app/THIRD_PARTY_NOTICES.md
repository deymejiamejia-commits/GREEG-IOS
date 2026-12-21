# Third-party notices and credits

3105 is developed and designed by [YangJiii](https://x.com/duongduong0908). It also incorporates ideas, formats, research, or implementation foundations from the following community work.

| Project/person | Contribution acknowledged by 3105 | Upstream |
| --- | --- | --- |
| 0xjohnnydev and FilzaSlop contributors | MHA-C2 app-data discovery and sandbox-escape foundation | [FilzaSlop](https://github.com/0xjohnnydev/FilzaSlop) |
| CrazyMind90 | FilzaSlop sandbox-escape foundation | [GitHub profile](https://github.com/CrazyMind90) |
| LeminLimez and contributors | Pocket Poster, Nugget, and the `.tendies` package format | [Pocket-Poster](https://github.com/leminlimez/Pocket-Poster) |
| forcequitOS | `bad_query` and `worse_query` sandbox-escape research | [GitHub profile](https://github.com/forcequitOS) |
| opa334 and Dopamine contributors | Kernel-exploit research foundation | [Dopamine](https://github.com/opa334/Dopamine) |
| Johnny Franks and AirCard-iOS contributors | AirLift wallpaper handshake reference and Grappa framework integration/candidate tokens (MIT) | [AirCard-iOS](https://github.com/Mak5er/AirCard-iOS) |
| Jackson Coxson and idevice contributors | Native device transport, Remote Pairing, RSD and FileService (MIT) | [idevice](https://github.com/jkcoxson/idevice) |

Original portions of 3105 are distributed under GPL-3.0. Pocket-Poster also publishes a GPL-3.0 license in its upstream repository. FilzaSlop did not expose a repository license through GitHub when this notice was prepared. Review each upstream project and its current terms before redistributing derived code.

The 3105 license applies only to material for which the project owner has the right to grant that license. This file provides attribution; it does not replace upstream copyright or license notices and does not relicense third-party material.

The Grappa adaptation retains the upstream MIT license notice in `ThreeOneOSFive/airlift/AirLiftGrappa.h`. Local device-session validation is preferred. For the known `(1, 0, 1)` protocol only, an unverified compatibility token may be offered to ATC, explicitly logged as such. No transfer commands are sent unless the remote sync reaches AssetManifest; local validation is not treated as remote acceptance.

Beta 5 also adapts the AirCard-iOS multi-host tunnel listener strategy from
commit `40640c4d827aeab8d798285b57d24fcf6be070d0`. The adaptation is applied to
idevice commit `3854a5df4a5a6dee71ffce4d8befc2ea356a8065`, retaining 3105's full
FileService and raw-stream ABI. Rebuild details are in `native/README.md`.

## AirCard-iOS and idevice MIT licenses

Copyright (c) 2026 Johnny Franks

Copyright 2026 Jackson Coxson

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
