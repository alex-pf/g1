"""Доверенная сторона Actions и проверка квитанции для Fabric."""

import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import urllib.request

from preview import MAX_ARCHIVE, Target, validate_origin

REPO = "alex-pf/g1"
QUERY = """
query($pr:Int!) {
  repository(owner:"alex-pf", name:"g1") {
    pullRequest(number:$pr) {
      state headRefOid baseRefName
      closingIssuesReferences(first:100) {
        nodes { number state repository { nameWithOwner } }
      }
    }
  }
}
"""


def validate_pull(target, pull):
    if (not pull or pull["state"] != "OPEN" or pull["baseRefName"] != "main"
            or pull["headRefOid"] != target.sha):
        raise ValueError("Нужен актуальный head открытого PR в main")
    for issue in pull["closingIssuesReferences"]["nodes"]:
        if (issue["repository"]["nameWithOwner"] == REPO
                and issue["number"] == int(target.issue) and issue["state"] == "OPEN"):
            return
    raise ValueError("PR не связан с открытой issue G1 через closingIssuesReferences")


def api(*args, output=subprocess.PIPE):
    return subprocess.run(["gh", "api", *args], stdout=output, check=True,
                          env={"PATH": os.environ["PATH"], "GH_TOKEN": os.environ["GH_TOKEN"],
                               "HOME": os.environ["HOME"]}).stdout


def check(target):
    result = json.loads(api("graphql", "-f", f"query={QUERY}", "-F", f"pr={target.pr}"))
    validate_pull(target, result["data"]["repository"]["pullRequest"])


def validate_artifact(meta, run, attempt, artifact):
    if (meta["name"] != f"web-{run}-{attempt}" or meta["workflow_run"]["id"] != int(run)
            or meta["id"] != int(artifact) or meta["expired"]
            or not 0 < meta["size_in_bytes"] <= MAX_ARCHIVE):
        raise ValueError("Артефакт не соответствует сборке")


def download(out):
    artifact = str(int(os.environ["ARTIFACT_ID"]))
    endpoint = f"repos/{REPO}/actions/artifacts/{artifact}"
    meta = json.loads(api(endpoint))
    validate_artifact(meta, os.environ["GITHUB_RUN_ID"], os.environ["BUILD_ATTEMPT"], artifact)
    api(endpoint + "/zip", output=out)
    if out.tell() != meta["size_in_bytes"]:
        raise ValueError("Не совпадает размер архива")
    out.seek(0)


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        raise ValueError("Перенаправление на превью запрещено")


def fetch(url):
    with urllib.request.build_opener(NoRedirect).open(url, timeout=15) as response:
        data = response.read(1024**2 + 1)
        if response.status != 200 or len(data) > 1024**2:
            raise ValueError("Не удалось проверить публикацию")
        return data


def verify(target, origin, receipt):
    expected = target.identity(origin)
    if (set(receipt) != set(expected) | {"index_sha256"}
            or any(receipt[k] != v or type(receipt[k]) is not type(v)
                   for k, v in expected.items())):
        raise ValueError("Неверная квитанция")
    url = expected["url"]
    if json.loads(fetch(url + "receipt.json")) != receipt:
        raise ValueError("Квитанция на хосте не совпадает")
    if hashlib.sha256(fetch(url)).hexdigest() != receipt["index_sha256"]:
        raise ValueError("index.html не совпадает с квитанцией")


def transfer(action, target, hostname, archive, tmp):
    key, known = tmp / "key", tmp / "known_hosts"
    key.write_text(os.environ["PREVIEW_SSH_KEY"].strip() + "\n")
    key.chmod(0o600)
    known.write_text(os.environ["PREVIEW_KNOWN_HOSTS"].strip() + "\n")
    return json.loads(subprocess.check_output([
        "ssh", "-F", "/dev/null", "-T", "-i", str(key),
        "-o", "BatchMode=yes", "-o", "IdentitiesOnly=yes", "-o", "ConnectTimeout=15",
        "-o", "StrictHostKeyChecking=yes", "-o", f"UserKnownHostsFile={known}",
        "-o", "GlobalKnownHostsFile=/dev/null", f"g1-preview@{hostname}",
        action, target.issue, target.pr, target.sha,
    ], stdin=archive, env={"PATH": os.environ["PATH"]}, timeout=180))


def main(action):
    target = Target(os.environ["ISSUE"], os.environ["PR"], os.environ["SHA"])
    if action == "check":
        if os.environ["ACTION"] == "publish":
            check(target)
        elif os.environ["ACTION"] != "cleanup":
            raise ValueError("Неизвестная операция")
        return
    origin = os.environ["PREVIEW_ORIGIN"]
    hostname = validate_origin(origin)
    if action == "verify":
        verify(target, origin, json.load(sys.stdin))
        return
    if action not in ("publish", "cleanup"):
        raise ValueError("Неизвестная операция")
    with tempfile.TemporaryDirectory(dir=os.environ["RUNNER_TEMP"]) as folder:
        tmp = Path(folder)
        with (tmp / "web.zip").open("w+b") as archive:
            if action == "publish":
                download(archive)
                check(target)
            receipt = transfer(action, target, hostname, archive, tmp)
    if action == "publish":
        verify(target, origin, receipt)
        check(target)
    elif receipt != {**target.identity(origin), "removed": True}:
        raise ValueError("Хост не подтвердил очистку")
    (Path(os.environ["RUNNER_TEMP"]) / "receipt.json").write_text(json.dumps(receipt) + "\n")


if __name__ == "__main__":
    main(sys.argv[1])
