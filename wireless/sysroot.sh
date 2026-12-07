#!/usr/bin/env bash
# Build an isolated, verified Ubuntu Noble ARM64 sysroot without root.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=${BUILD_DIR:-"$here/../build/wireless"}
mkdir -p "$out"
cd "$out"
base=https://ports.ubuntu.com/ubuntu-ports
if [ "${OFFLINE:-0}" != 1 ]; then
    curl -fLsS --retry 2 "$base/dists/noble/InRelease" -o InRelease
    curl -fLsS --retry 2 "$base/dists/noble/main/binary-arm64/Packages.xz" -o Packages.xz
fi
gpgv --keyring /usr/share/keyrings/ubuntu-archive-keyring.gpg InRelease
awk 'length($1)==64 && $3=="main/binary-arm64/Packages.xz"{print $1," Packages.xz"}' InRelease | sha256sum -c -
python3 - <<'PY'
import hashlib, lzma, os, pathlib, subprocess
base = "https://ports.ubuntu.com/ubuntu-ports/"
names = set("libc6-dev linux-libc-dev libgcc-13-dev libssl-dev libnl-3-dev libnl-genl-3-dev zlib1g-dev libc6 libgcc-s1".split())
debs = pathlib.Path("debs")
debs.mkdir(exist_ok=True)
with lzma.open("Packages.xz", "rt") as index:
    for paragraph in index.read().split("\n\n"):
        fields = dict(line.split(": ", 1) for line in paragraph.splitlines()
                      if ": " in line and not line.startswith(" "))
        name = fields.get("Package")
        if name not in names:
            continue
        path = debs / (name + ".deb")
        if not path.exists() and os.getenv("OFFLINE") != "1":
            subprocess.run(["curl", "-fLsS", "--retry", "2", base + fields["Filename"],
                            "-o", str(path)], check=True)
        if hashlib.sha256(path.read_bytes()).hexdigest() != fields["SHA256"]:
            raise SystemExit(f"Checksum mismatch: {path}")
        subprocess.run(["dpkg-deb", "-x", str(path), "sysroot"], check=True)
        print(name, fields["Version"])
        names.remove(name)
if names:
    raise SystemExit(f"Missing packages: {sorted(names)}")
PY
