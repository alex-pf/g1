"""Принудительная команда SSH. Никогда не запускает файлы из сборки."""

import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import sys
import tempfile
import zipfile

from preview import MAX_ARCHIVE, Target

MAX_UNPACKED = 250 * 1024**2
ROOT = Path("/srv/g1-preview")
COMPONENT = re.compile(r"[a-zA-Z0-9_][a-zA-Z0-9_.-]*")


def unpack(stream, stage, target):
    total = 0
    with zipfile.ZipFile(stream) as archive:
        if len(archive.infolist()) > 5000:
            raise ValueError("Слишком много файлов")
        for entry in archive.infolist():
            name = entry.orig_filename.removesuffix("/")
            kind = stat.S_IFDIR if entry.is_dir() else stat.S_IFREG
            total += entry.file_size
            if (total > MAX_UNPACKED or len(name) > 400 or name == "receipt.json"
                    or not all(COMPONENT.fullmatch(part) for part in name.split("/"))
                    or stat.S_IFMT(entry.external_attr >> 16) not in (0, kind)
                    or entry.compress_type not in (zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED)):
                raise ValueError("Недопустимый файл или размер архива")
            if entry.is_dir():
                continue
            dest = stage / name
            dest.parent.mkdir(parents=True, exist_ok=True)
            with archive.open(entry) as src, dest.open("xb") as out:
                shutil.copyfileobj(src, out)
    for name in ("index.html", "flutter_bootstrap.js", "main.dart.js"):
        if not (stage / name).is_file() or not (stage / name).stat().st_size:
            raise ValueError(f"Нет {name}")
    index = stage / "index.html"
    if index.stat().st_size > 1024**2:
        raise ValueError("Слишком большой index.html")
    html = index.read_bytes()
    if f'<base href="{target.path}">'.encode() not in html:
        raise ValueError("Неверный base href")
    return hashlib.sha256(html).hexdigest()


def receive(root, origin, command, stream):
    action, issue, pr, sha = command.split(" ")
    if action not in ("publish", "cleanup"):
        raise ValueError("Команда не разрешена")
    target = Target(issue, pr, sha)
    identity = target.identity(origin)
    site = root / "public" / target.path.lstrip("/")
    with tempfile.TemporaryDirectory(dir=root) as tmp:
        tmp = Path(tmp)
        if action == "publish":
            # Считываем stdin и при повторе, чтобы SSH не оборвал передачу.
            with (tmp / "web.zip").open("wb") as out:
                while chunk := stream.read(1024**2):
                    if out.tell() + len(chunk) > MAX_ARCHIVE:
                        raise ValueError("Слишком большой архив")
                    out.write(chunk)
        with (root / "lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            if site.exists():
                receipt = json.loads((site / "receipt.json").read_bytes())
                if any(receipt[k] != v for k, v in identity.items()):
                    raise ValueError("Публикация принадлежит другой задаче")
                if action == "publish":
                    return receipt
                site.rename(tmp / "removed")
            if action == "cleanup":
                return {**identity, "removed": True}
            stage = tmp / "site"
            stage.mkdir()
            digest = unpack(tmp / "web.zip", stage, target)
            receipt = {**identity, "index_sha256": digest}
            (stage / "receipt.json").write_text(json.dumps(receipt) + "\n")
            site.parent.mkdir(parents=True, exist_ok=True)
            stage.rename(site)
            return receipt


if __name__ == "__main__":
    os.umask(0o022)
    origin = Path(__file__).with_name("origin").read_text().strip()
    print(json.dumps(receive(ROOT, origin, os.environ["SSH_ORIGINAL_COMMAND"], sys.stdin.buffer)))
