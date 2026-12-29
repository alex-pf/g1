from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


class Installer(unittest.TestCase):
    def setUp(self):
        (ROOT / "build").mkdir(exist_ok=True)
        folder = tempfile.TemporaryDirectory(dir=ROOT / "build")
        self.addCleanup(folder.cleanup)
        self.tmp = Path(folder.name)
        self.pub = self.tmp / "deploy.pub"
        # Публичное поле Ed25519 для проверки формата, приватного ключа нет.
        self.pub.write_text("ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA fixture\n")
        self.out = self.tmp / "config"

    def render(self, origin):
        return subprocess.run(["bash", "tool/preview/install.sh", "--render", self.out,
                               origin, self.pub], cwd=ROOT, capture_output=True, text=True)

    def test_render_idempotent(self):
        for _ in range(2):
            result = self.render("https://preview.invalid")
            self.assertEqual(result.returncode, 0, result.stderr)
        key = (self.out / "authorized_keys").read_text()
        self.assertTrue(key.startswith('restrict,command="/usr/bin/python3 -Es '))
        self.assertIn('host.py" ssh-ed25519 ', key)
        self.assertEqual(len(key.splitlines()), 1)
        self.assertEqual((self.out / "origin").read_text().strip(), "https://preview.invalid")
        caddy = (self.out / "g1-preview.caddy").read_text()
        self.assertIn("preview.invalid {", caddy)
        self.assertIn("root * /srv/g1-preview/public", caddy)
        self.assertIn("file_server", caddy)
        self.assertIn("Service-Worker", caddy)
        self.assertNotIn("reverse_proxy", caddy)

    def test_no_production_or_extra_keys(self):
        self.assertNotEqual(self.render("https://alex-pf.github.io").returncode, 0)
        self.pub.write_text(self.pub.read_text() * 2)
        self.assertNotEqual(self.render("https://preview.invalid").returncode, 0)
        self.assertFalse((self.out / "authorized_keys").exists())
