#!/usr/bin/env python3
"""Packs one Linux export as <App>-<version>-linux-<arch>.tar.gz: an <App>/ folder with the binary (pck embedded),
<App>.desktop, <App>.png, README.txt and COPYRIGHT.txt. Owner root, fixed modes, no macOS metadata.
Usage: linux-package.py <app> <version> <arch> <binary> <icon.png> <COPYRIGHT.txt> <out dir>
The in-app updater unpacks this layout (core/update_check.gd linux_plan): keep the folder and binary names."""
import io, pathlib, sys, tarfile, time

app, version, arch, binary, icon, notices, out = sys.argv[1:8]
if arch not in ("x86_64", "arm64"):
    sys.exit(f"unknown architecture {arch}")
desktop = f"""[Desktop Entry]
Type=Application
Name={app}
Comment=Chess, Backgammon and Mancala
Exec="@DIR@/{app}"
Icon=@DIR@/{app}.png
Terminal=false
Categories=Game;BoardGame;
"""
readme = (f"{app} {version} for Linux ({arch}). Run ./{app} from this folder; for an app-menu entry run here: "
          f"mkdir -p ~/.local/share/applications && "
          f"sed \"s|@DIR@|$PWD|g\" {app}.desktop > ~/.local/share/applications/{app}.desktop\n")
files = [
    (app, pathlib.Path(binary).read_bytes(), 0o755),
    (f"{app}.desktop", desktop.encode(), 0o644),
    (f"{app}.png", pathlib.Path(icon).read_bytes(), 0o644),
    ("README.txt", readme.encode(), 0o644),
    ("COPYRIGHT.txt", pathlib.Path(notices).read_bytes(), 0o644),
]
if files[0][1][:4] != b"\x7fELF":
    sys.exit(f"{binary} is not an ELF binary")
now = int(time.time())
dest = pathlib.Path(out) / f"{app}-{version}-linux-{arch}.tar.gz"


def info(name, size, mode, kind=tarfile.REGTYPE):
    i = tarfile.TarInfo(name)
    i.size, i.mode, i.type, i.mtime = size, mode, kind, now
    i.uid = i.gid = 0
    i.uname = i.gname = "root"
    return i


with tarfile.open(dest, "w:gz", format=tarfile.USTAR_FORMAT) as tar:
    tar.addfile(info(app, 0, 0o755, tarfile.DIRTYPE))
    for name, data, mode in files:
        tar.addfile(info(f"{app}/{name}", len(data), mode), io.BytesIO(data))
print(dest)
