"""Garante que segredos e dumps não entram no Git nem na imagem."""
import pathlib
import unittest

RAIZ = pathlib.Path(__file__).resolve().parent.parent
BLOQUEADOS = [".env", "secrets/", "backups/"]


class TestSeguranca(unittest.TestCase):
    def linhas(self, nome):
        return {l.strip() for l in (RAIZ / nome).read_text(encoding="utf-8").splitlines()}

    def test_gitignore_bloqueia_segredos(self):
        self.assertTrue(set(BLOQUEADOS) <= self.linhas(".gitignore"))

    def test_dockerignore_bloqueia_segredos(self):
        self.assertTrue(set(BLOQUEADOS) <= self.linhas(".dockerignore"))

    def test_compose_usa_secrets_para_senhas(self):
        compose = (RAIZ / "compose.yaml").read_text(encoding="utf-8")
        self.assertIn("MYSQL_ROOT_PASSWORD_FILE", compose)
        self.assertIn("MYSQL_PASSWORD_FILE", compose)
        self.assertNotIn("MYSQL_ROOT_PASSWORD:", compose)

    def test_env_example_sem_senha(self):
        self.assertNotIn("PASSWORD", (RAIZ / ".env.example").read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
