"""Check tracked files, local Markdown links and common accidental exports."""
from pathlib import Path
import re
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
tracked = set(subprocess.check_output(["git", "ls-files", "-z"], cwd=root).decode().split("\0"))
tracked.discard("")
errors = []
for name in sorted(tracked):
    path = root / name
    if path.is_symlink() or not path.is_file():
        errors.append(f"{name}: expected a regular file")
        continue
    raw = path.read_bytes()
    if b"\0" in raw or len(raw) > 1_000_000:
        errors.append(f"{name}: binary or oversized file")
        continue
    text = raw.decode("utf-8")
    if re.search(r"(?i)\.(?:img|dtb|ucode|pnvm|ko|apk|jar|log|pem|key|leases|pcap|conf)$", name):
        errors.append(f"{name}: private or generated file type")
    if re.search(r"-----BEGIN [A-Z ]*PRIVATE KEY-----|gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}", text):
        errors.append(f"{name}: possible secret")
    if path.suffix != ".md":
        continue
    for ref in re.findall(r"\]\(([^ )]+)\)", text):
        ref = ref.split("#", 1)[0]
        if not ref or ref.startswith(("https://", "http://", "mailto:")):
            continue
        target = (path.parent / ref).resolve()
        if not target.is_relative_to(root):
            errors.append(f"{name}: link escapes repository")
            continue
        dest = target.relative_to(root).as_posix()
        if dest not in tracked and not any(f.startswith(dest + "/") for f in tracked):
            errors.append(f"{name}: missing link {ref}")
if not tracked:
    errors.append("Run inside a Git checkout with tracked files.")
if errors:
    sys.exit("\n".join(errors))
print(f"Checked {len(tracked)} tracked files.")
