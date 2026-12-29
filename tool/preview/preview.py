"""Общий контракт G1 между Actions и отдельным статическим хостом."""

from dataclasses import dataclass
import re

MAX_ARCHIVE = 100 * 1024**2


def validate_origin(origin):
    label = r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?"
    match = re.fullmatch(rf"https://((?:{label}\.)+[a-z]{{2,63}})", origin)
    if not match or len(match[1]) > 253 or match[1] == "alex-pf.github.io":
        raise ValueError("Нужен отдельный HTTPS origin без пути и порта")
    return match[1]


@dataclass(frozen=True)
class Target:
    issue: str
    pr: str
    sha: str

    def __post_init__(self):
        if not all(re.fullmatch("[1-9][0-9]{0,8}", n) for n in (self.issue, self.pr)):
            raise ValueError("Нужны номера issue и PR")
        if not re.fullmatch("[0-9a-f]{40}", self.sha):
            raise ValueError("Нужен полный head SHA")

    @property
    def path(self):
        return f"/pr/{self.pr}/{self.sha}/"

    def identity(self, origin):
        validate_origin(origin)
        return dict(version=1, issue=int(self.issue), pr=int(self.pr),
                    sha=self.sha, url=origin + self.path)
