"""Scan tracked file contents before release. Optional local .privacy-denylist:
one literal per line, case-insensitive; blank lines and # comments are ignored.
"""
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parent.parent
DENYLIST = ".privacy-denylist"
BINARY_MEDIA = {".png", ".jpg", ".jpeg", ".gif", ".webp", ".bmp"}
PATTERNS = (
    ("Windows user-profile path", re.compile(r"\b[A-Za-z]:[\\/]+Users[\\/]+[^\\/\s\"'<>]+", re.I)),
    ("drive-letter Steam path", re.compile(
        r"\b[A-Za-z]:[\\/]+(?:[^\r\n\"'<>]*?[\\/]+)?(?:SteamLibrary|Steam|steamapps)(?=[\\/]|[\s\"'<>]|$)", re.I)),
    ("email address", re.compile(r"(?<![\w.+-])[A-Z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Z0-9](?:[A-Z0-9-]*[A-Z0-9])?(?:\.[A-Z0-9](?:[A-Z0-9-]*[A-Z0-9])?)+(?![\w.-])", re.I)),
)


def findings(text, denied=()):
    for number, line in enumerate(text.splitlines(), 1):
        for reason, pattern in PATTERNS:
            if pattern.search(line):
                yield number, reason
        if any(literal in line.casefold() for literal in denied):
            yield number, "local denylist match"


def main():
    try:
        result = subprocess.run(["git", "ls-files", "-z"], cwd=ROOT,
                                capture_output=True, check=True)
    except (OSError, subprocess.CalledProcessError) as exc:
        print(f"Privacy check could not list tracked files: {exc}", file=sys.stderr)
        return 1
    paths = [p.decode("utf-8") for p in result.stdout.split(b"\0") if p]
    if DENYLIST in paths:
        print(f"{DENYLIST}: must stay untracked; it contains private local rules")
        return 1
    deny_path = ROOT / DENYLIST
    denied = [line.strip().casefold() for line in deny_path.read_text(encoding="utf-8").splitlines()
              if line.strip() and not line.lstrip().startswith("#")] if deny_path.exists() else []
    count = 0
    for relative in paths:
        path = ROOT / relative
        if not path.exists():  # A tracked file deleted in the working tree.
            continue
        if path.suffix.casefold() in BINARY_MEDIA:
            continue
        try:
            text = path.read_bytes().decode("utf-8", errors="replace")
        except OSError as exc:
            print(f"{relative}: could not read file: {exc}")
            count += 1
            continue
        for line, reason in findings(text, denied):
            # Report the location without echoing private strings into CI logs.
            print(f"{relative}:{line}: {reason}")
            count += 1
    if count:
        print(f"Privacy check FAILED: {count} finding(s).")
        return 1
    print(f"Privacy check passed ({len(paths)} tracked files).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
