"""Confere se a versão da página corresponde ao arquivo VERSION.

Executar na raiz do projeto: python3 -m unittest discover -s tests -v
"""
import pathlib
import re
import unittest

RAIZ = pathlib.Path(__file__).resolve().parent.parent


class TestVersao(unittest.TestCase):
    def setUp(self):
        self.versao = (RAIZ / "VERSION").read_text(encoding="utf-8").strip()
        self.html = (RAIZ / "app" / "index.html").read_text(encoding="utf-8")

    def test_version_segue_semver(self):
        self.assertRegex(self.versao, r"^\d+\.\d+\.\d+$",
                         "VERSION deve ter o formato MAIOR.MENOR.CORRECAO")

    def test_marcador_igual_a_version(self):
        marcador = re.search(r'data-versao="([^"]+)"', self.html)
        self.assertIsNotNone(marcador, "app/index.html não tem o atributo data-versao")
        self.assertEqual(marcador.group(1), self.versao,
                         "data-versao da página diverge do arquivo VERSION")

    def test_texto_visivel_igual_a_version(self):
        self.assertIn(f"Versão {self.versao}", self.html,
                      "o texto visível 'Versão X' diverge do arquivo VERSION")


if __name__ == "__main__":
    unittest.main()
