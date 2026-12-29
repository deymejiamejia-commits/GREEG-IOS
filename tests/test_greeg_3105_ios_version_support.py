"""La app debe tener via de acceso al contenedor en cada version de iOS.

Este test fija las versiones que deben funcionar: si alguien cambia la
politica de soporte y deja una version sin via, el build se para aqui.
"""
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
POLICY = (ROOT / "ThreeOneOSFive/helpers/SupportPolicy.swift").read_text(encoding="utf-8")
ACCESS = (ROOT / "ThreeOneOSFive/helpers/SandboxAccess.swift").read_text(encoding="utf-8")
EXPLOIT = (ROOT / "ThreeOneOSFive/helpers/KernelExploit.swift").read_text(encoding="utf-8")


class IosVersionSupportTests(unittest.TestCase):
    def test_kernel_keeps_its_verified_ranges(self):
        # 17.0-17.7, 18.0-18.7.1 y 26.0 (offsets ya presentes en offsets.m).
        self.assertIn("if major == 17 {", POLICY)
        self.assertIn("return minor <= 7", POLICY)
        self.assertIn("if major == 18 {", POLICY)
        self.assertIn("if major == 26 {", POLICY)
        self.assertIn("return minor == 0", POLICY)

    def test_bad_query_and_worse_query_cover_the_rest(self):
        # bad_query: 26.0-26.6.1. worse_query: 26.6.2-26.7.2 y 27.0-27.3.
        self.assertIn("guard major == 26, minor >= 0, patch >= 0 else { return false }", POLICY)
        self.assertIn("return minor < 6 || (minor == 6 && patch <= 1)", POLICY)
        self.assertIn("return (minor == 6 && patch >= 2) || (minor == 7 && patch <= 2)", POLICY)
        self.assertIn("return minor <= 3", POLICY)

    def test_every_ios_27_release_keeps_a_backend(self):
        # 27.0, 27.0.1, 27.1, 27.2, 27.2.1 y 27.3 entran por worse_query.
        self.assertIn("static let ios27PublicTestVersions = [\"iOS 27.0\", \"iOS 27.1\", \"iOS 27.2\", \"iOS 27.3\"]", POLICY)
        self.assertIn("major == 27 && (0...3).contains(minor)", POLICY)

    def test_access_falls_back_to_the_other_backends(self):
        # Si la via de la version falla se prueban las demas, para que el
        # contenedor del juego se abra tambien en versiones sin via verificada.
        self.assertIn("otrasVias(path:", ACCESS)
        self.assertIn("bad_query(&pathC, true, nil, false)", ACCESS)
        self.assertIn("FFWorseQueryGrantPath(path, false)", ACCESS)
        self.assertIn("hasBadQueryAccess || SandboxAccess.hasAppGroup", EXPLOIT)


if __name__ == "__main__":
    unittest.main()
