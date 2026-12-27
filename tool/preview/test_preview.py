import hashlib
import io
import json
from pathlib import Path
import stat
import tempfile
import unittest
from unittest.mock import patch
import zipfile

from preview import Target, validate_origin
import client
import host

ROOT = Path(__file__).resolve().parents[2]
ORIGIN = "https://preview.invalid"
SHA = "a" * 40
TARGET = Target("12", "34", SHA)


def pull():
    return {
        "state": "OPEN", "headRefOid": SHA, "baseRefName": "main",
        "closingIssuesReferences": {"nodes": [
            {"number": 12, "state": "OPEN", "repository": {"nameWithOwner": "alex-pf/g1"}}
        ]},
    }


def files(target=TARGET):
    return {
        "index.html": f'<base href="{target.path}">'.encode(),
        "flutter_bootstrap.js": b"loader",
        "main.dart.js": b"app",
        "assets/fonts/MaterialIcons-Regular.otf": b"font",
        "canvaskit/chromium/canvaskit.wasm": b"wasm",
    }


def archive(entries):
    data = io.BytesIO()
    with zipfile.ZipFile(data, "w", zipfile.ZIP_DEFLATED) as out:
        for name, value in entries.items():
            out.writestr(name, value)
    data.seek(0)
    return data


class Contract(unittest.TestCase):
    def test_cleanup_does_not_depend_on_live_pr(self):
        env = dict(ISSUE="12", PR="34", SHA=SHA, ACTION="cleanup")
        with patch.object(client.os, "environ", env), patch.object(client, "check") as check:
            client.main("check")
            check.assert_not_called()
            env["ACTION"] = "publish"
            client.main("check")
            check.assert_called_once_with(TARGET)
            env["ACTION"] = "shell"
            with self.assertRaises(ValueError):
                client.main("check")

    def test_strict_inputs(self):
        for bad in ["0", "-1", "01", "1/2", "1\n", "$(id)", "１２", ""]:
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                Target(bad, "34", SHA)
            with self.assertRaises(ValueError):
                Target("12", bad, SHA)
        for bad in [SHA[:7], SHA.upper(), "g" * 40, SHA + "\n", "../main"]:
            with self.assertRaises(ValueError):
                Target("12", "34", bad)
        self.assertEqual(TARGET.path, f"/pr/34/{SHA}/")

    def test_origin(self):
        self.assertEqual(validate_origin(ORIGIN), "preview.invalid")
        for bad in ["", "http://preview.invalid", "https://alex-pf.github.io",
                    "https://ALEX-PF.github.io.", "https://alex-pf.github.io:443",
                    ORIGIN + "/g1/", ORIGIN + "?", ORIGIN + "#x", ORIGIN + "@evil.net",
                    "https://-oProxyCommand=x", ORIGIN + "\n", "https://127.0.0.1"]:
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                validate_origin(bad)

    def test_pr_identity_and_issue_link(self):
        client.validate_pull(TARGET, pull())
        for key, value in [("state", "CLOSED"), ("headRefOid", "b"*40),
                           ("baseRefName", "dev"), ("closingIssuesReferences", {"nodes": []})]:
            with self.subTest(key=key), self.assertRaises(ValueError):
                client.validate_pull(TARGET, {**pull(), key: value})
        for change in [{"number": 42}, {"state": "CLOSED"},
                       {"repository": {"nameWithOwner": "other/g1"}}]:
            data = pull()
            data["closingIssuesReferences"]["nodes"][0].update(change)
            with self.assertRaises(ValueError):
                client.validate_pull(TARGET, data)

    def test_artifact_must_belong_to_this_run(self):
        meta = {"name": "web-52-1", "workflow_run": {"id": 52}, "size_in_bytes": 100,
                "expired": False, "id": 9}
        client.validate_artifact(meta, "52", "1", "9")
        for change in [{"name": "web-52-2"}, {"workflow_run": {"id": 42}}, {"id": 10},
                       {"expired": True}, {"size_in_bytes": 2**30}]:
            with self.assertRaises(ValueError):
                client.validate_artifact({**meta, **change}, "52", "1", "9")


class Publication(unittest.TestCase):
    def setUp(self):
        (ROOT / "build").mkdir(exist_ok=True)
        tmp = tempfile.TemporaryDirectory(dir=ROOT / "build")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.web = self.root / "public"
        self.site = self.web / TARGET.path.lstrip("/")

    def send(self, command="publish", data=None, target=TARGET):
        return host.receive(self.root, ORIGIN,
                            f"{command} {target.issue} {target.pr} {target.sha}",
                            archive(files(target) if data is None else data))

    def test_dispatch_to_receipt_and_cleanup(self):
        env = dict(ISSUE="12", PR="34", SHA=SHA, ARTIFACT_ID="9", GITHUB_RUN_ID="52",
                   BUILD_ATTEMPT="1", RUNNER_TEMP=str(self.root), PREVIEW_ORIGIN=ORIGIN,
                   PREVIEW_SSH_KEY="fixture", PREVIEW_KNOWN_HOSTS="fixture", PATH="")
        artifact = archive(files()).getvalue()

        def github(endpoint, *args, output=None):
            if endpoint == "graphql":
                return json.dumps({"data": {"repository": {"pullRequest": pull()}}})
            if endpoint.endswith("/zip"):
                output.write(artifact)
                return
            self.assertEqual(endpoint, "repos/alex-pf/g1/actions/artifacts/9")
            return json.dumps({"id": 9, "name": "web-52-1", "workflow_run": {"id": 52},
                               "expired": False, "size_in_bytes": len(artifact)})

        def ssh(args, stdin, env, timeout):
            self.assertIn("StrictHostKeyChecking=yes", args)
            self.assertEqual(args[-5], "g1-preview@preview.invalid")
            self.assertEqual(set(env), {"PATH"})
            return json.dumps(host.receive(self.root, ORIGIN, " ".join(args[-4:]), stdin))

        def fetch(url):
            path = url.removeprefix(ORIGIN + TARGET.path)
            return (self.site / (path or "index.html")).read_bytes()

        output = self.root / "receipt.json"
        with (patch.object(client.os, "environ", env), patch.object(client, "api", side_effect=github) as gh,
              patch.object(client.subprocess, "check_output", side_effect=ssh),
              patch.object(client, "fetch", side_effect=fetch)):
            client.main("publish")
            self.assertEqual(output.read_bytes(), (self.site / "receipt.json").read_bytes())
            output.unlink()
            with patch.object(client, "fetch", return_value=b"{}"), self.assertRaises(ValueError):
                client.main("publish")
            self.assertFalse(output.exists())
            gh.reset_mock()
            client.main("cleanup")
            gh.assert_not_called()
            self.assertEqual(json.loads(output.read_bytes()), {**TARGET.identity(ORIGIN), "removed": True})
            self.assertFalse(self.site.exists())

    def test_receipt_and_live_probe(self):
        receipt = self.send()
        expected = {"version": 1, "issue": 12, "pr": 34, "sha": SHA,
                    "url": ORIGIN + TARGET.path}
        for key, value in expected.items():
            self.assertEqual(receipt[key], value)
        self.assertEqual(receipt["index_sha256"], hashlib.sha256(files()["index.html"]).hexdigest())
        self.assertEqual(json.loads((self.site / "receipt.json").read_bytes()), receipt)
        self.assertEqual((self.site / "main.dart.js").read_bytes(), b"app")

        def fetch(url):
            self.assertTrue(url.startswith(receipt["url"]))
            return (self.site / (url.removeprefix(receipt["url"]) or "index.html")).read_bytes()

        with patch.object(client, "fetch", side_effect=fetch):
            client.verify(TARGET, ORIGIN, receipt)
            for key, bad in [("pr", 35), ("issue", 23), ("sha", "b"*40),
                             ("url", "https://alex-pf.github.io/g1/"), ("version", 0)]:
                with self.assertRaises(ValueError):
                    client.verify(TARGET, ORIGIN, {**receipt, key: bad})
            (self.site / "receipt.json").write_text("{}")
            with self.assertRaises(ValueError):
                client.verify(TARGET, ORIGIN, receipt)
            (self.site / "receipt.json").write_text(json.dumps(receipt))
            (self.site / "index.html").write_bytes(b"wrong")
            with self.assertRaises(ValueError):
                client.verify(TARGET, ORIGIN, receipt)

    def test_retry_immutable_and_cleanup_scoped(self):
        receipt = self.send()
        other = Target("12", "34", "b"*40)
        self.send(target=other)
        self.assertEqual(self.send(data={**files(), "main.dart.js": b"changed"}), receipt)
        self.assertEqual((self.site / "main.dart.js").read_bytes(), b"app")
        for command in ["publish", "cleanup"]:
            with self.assertRaises(ValueError):
                self.send(command, target=Target("13", "34", SHA))
        self.send("cleanup")
        self.send("cleanup")
        self.assertFalse(self.site.exists())
        self.assertTrue((self.web / other.path.lstrip("/") / "index.html").is_file())

    def test_invalid_archive_never_visible(self):
        link = zipfile.ZipInfo("assets/link")
        link.external_attr = (stat.S_IFLNK | 0o777) << 16
        for bad in ["../escape", "/abs", "a/../b", "a//b", "a\\b", ".htaccess",
                    "receipt.json", "filename\n", link]:
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                self.send(data={**files(), bad: b"bad"})
        for bad in [{}, {**files(), "index.html": b'<base href="/g1/">'},
                    {**files(), "main.dart.js": b""}]:
            with self.assertRaises(ValueError):
                self.send(data=bad)
        with patch.object(host, "MAX_UNPACKED", 10), self.assertRaises(ValueError):
            self.send()
        self.assertFalse(self.site.exists())
        self.assertFalse((self.root / "escape").exists())

    def test_zip_directories_and_limits(self):
        with patch.object(host, "MAX_ARCHIVE", 10), self.assertRaises(ValueError):
            self.send()
        self.assertFalse(self.site.exists())
        self.send(data={"assets/": b"", **files()})
        self.assertTrue((self.site / "assets/fonts/MaterialIcons-Regular.otf").exists())

    def test_forced_command_only(self):
        for cmd in ["", "sh", f"cleanup 12 34 {SHA}; id", "publish 12 34 ../"]:
            with self.assertRaises(ValueError):
                host.receive(self.root, ORIGIN, cmd, io.BytesIO())


if __name__ == "__main__":
    unittest.main()
