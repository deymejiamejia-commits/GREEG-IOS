from pathlib import Path
p = Path('ThreeOneOSFive/DRTExternalUI.swift')
s = p.read_text()

# 1) El video es el fondo de toda la pantalla (un solo reproductor).
viejo_root = """            LinearGradient(colors: [.black.opacity(0.74),
                                    Color(red: 0.12, green: 0.015, blue: 0.30).opacity(0.52),
                                    .black.opacity(0.80)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)"""
nuevo_root = """            // El video (el rayo morado) es el fondo de toda la pantalla y el
            // morado electrico va encima. El escenario no pinta nada encima:
            // el personaje y sus opciones quedan sueltos sobre este fondo.
            DRTLoopingBackdropView(videoName: "LucioBackgroundVideo",
                                   isPlaying: scenePhase == .active, fit: true)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            LinearGradient(colors: [.black.opacity(0.52),
                                    Color(red: 0.12, green: 0.015, blue: 0.30).opacity(0.34),
                                    .black.opacity(0.58)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)"""
assert viejo_root in s
s = s.replace(viejo_root, nuevo_root, 1)

# 2) El escenario deja de pintar: solo el video global de fondo.
viejo_stage = """        ZStack {
            // El rayo del video va detras del personaje y de sus opciones, no
            // detras de toda la app. Es cuadrado (4096x4096) y con resizeAspect
            // se ve entero, sin recortar.
            DRTLoopingBackdropView(videoName: "LucioBackgroundVideo",
                                   isPlaying: scenePhase == .active, fit: true)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            // Velo suave: el personaje tiene que leerse por encima del rayo.
            LinearGradient(colors: [.black.opacity(0.34), .black.opacity(0.06), .black.opacity(0.44)],
                           startPoint: .top, endPoint: .bottom)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }"""
nuevo_stage = """        // El escenario no pinta nada: el video de fondo de la pantalla es el
        // fondo del personaje y de sus opciones (Cuello, Cabeza, Pecho, Drag).
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }"""
assert viejo_stage in s
s = s.replace(viejo_stage, nuevo_stage, 1)
p.write_text(s)
print('video a pantalla completa y escenario transparente')
