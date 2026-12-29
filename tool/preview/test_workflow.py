from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]
WORKFLOWS = ROOT / ".github/workflows"


class Isolation(unittest.TestCase):
    def test_quality_gates_do_not_keep_checkout_token(self):
        ci = (WORKFLOWS / "ci.yml").read_text().split("\n  coverage-badge:")[0]
        self.assertIn("contents: read", ci)
        self.assertIn("persist-credentials: false", ci)
        self.assertIn("unittest discover -s tool/preview", ci)

    def test_preview(self):
        workflow = (WORKFLOWS / "preview.yml").read_text()
        build, deploy = workflow.split("\n  publish:\n")
        self.assertIn("workflow_dispatch:", build)
        self.assertIn("github.ref == 'refs/heads/main'", build)
        self.assertIn("github.repository == 'alex-pf/g1'", build)
        for word in ["pull_request_target", "write", "gh-pages", "secrets: inherit",
                     "self-hosted", "actions/cache"]:
            self.assertNotIn(word, workflow)
        for action in re.findall(r"uses: (\S+)", workflow):
            self.assertRegex(action, r"@([a-f0-9]{40})$")
        self.assertNotIn("secrets.", build)
        self.assertNotIn("environment:", build)
        self.assertIn("ref: ${{ inputs.sha }}", build)
        self.assertIn("git -C source rev-parse HEAD", build)
        self.assertIn("docker run", build)
        self.assertIn("persist-credentials: false", build)
        self.assertIn("needs: build", deploy)
        self.assertIn("environment: g1-preview", deploy)
        self.assertIn("ref: ${{ github.sha }}", deploy)
        self.assertNotIn("ref: ${{ inputs.sha }}", deploy)
        self.assertNotIn("flutter build", deploy)
        self.assertIn("receipt-", deploy)
        self.assertIn("run_attempt", deploy)

    def test_flutter(self):
        recipe = (ROOT / "tool/preview/Dockerfile").read_text()
        sdk = re.search(r'revision: "(\w{40})"', (ROOT / ".metadata").read_text())[1]
        self.assertIn(sdk, recipe)
        self.assertIn("flutter pub get --enforce-lockfile", recipe)
        self.assertIn("flutter build web --release --no-pub --base-href", recipe)

    def test_pages(self):
        pages = (WORKFLOWS / "pages.yml").read_text()
        self.assertIn("--base-href /g1/", pages)
        self.assertIn("publish_branch: gh-pages", pages)
        self.assertIn("force_orphan: true", pages)
        self.assertIn("contents: read", pages)
        self.assertIn("github.ref == 'refs/heads/main'", pages)
        self.assertNotIn("preview", pages)
