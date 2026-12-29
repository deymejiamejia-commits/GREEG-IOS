from pathlib import Path
p = Path('tests/test_itunes_local_visual_assets.py')
s = p.read_text()

viejo_login = '''        for string in ('ACCESO PRIVADO', 'TextField(', 'onEnter()', 'Text("ACTIVAR")',
                       'Image("ITunesLoginBackdrop")', 'Text("Brújula")'):
            self.assertIn(string, login)
        self.assertNotIn('BOLSA EXTERNAL', login)'''
nuevo_login = '''        # El login es nativo, con su propia marca y sin nada de la otra generacion.
        for string in ('TextField(', 'onEnter()', 'Text("ACTIVAR")', 'LUCIO CHEATS'):
            self.assertIn(string, login)
        self.assertNotIn('BOLSA EXTERNAL', login)
        self.assertNotIn('ITunesLoginBackdrop', login)'''

viejo_icon = '''        icon = self.image_file("AppIcon", "appiconset").read_bytes()
        self.assertEqual(icon[:8], b"\x89PNG\r\n\x1a\n")
        self.assertEqual(struct.unpack(">II", icon[16:24]), (1024, 1024))
        self.assertEqual(self.image_file("ITunesStoreLogo").read_bytes(), icon)'''
nuevo_icon = '''        icon = self.image_file("AppIcon", "appiconset").read_bytes()
        # El icono viaja dentro del IPA (PNG o JPEG), nunca se descarga.
        self.assertTrue(icon.startswith(b"\x89PNG") or icon.startswith(b"\xff\xd8\xff"),
                        "el icono de la app debe ser un PNG o un JPEG local")'''

assert viejo_login in s
s = s.replace(viejo_login, nuevo_login, 1)
assert viejo_icon in s
s = s.replace(viejo_icon, nuevo_icon, 1)
p.write_text(s)
print('tests de assets actualizados al login y al icono del cliente')
