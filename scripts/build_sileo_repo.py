#!/usr/bin/env python3
"""Build an unsigned tvOS .deb and a flat Sileo/APT repo (Packages) for GitHub Pages."""

import argparse
import gzip
import hashlib
import io
import os
import tarfile


PACKAGE_ID = "app.stremioorigin.appletv"
PACKAGE_NAME = "Stremio Autoplay"
ARCHITECTURE = "appletvos-arm64"
MAINTAINER = "Zwyft"
DESCRIPTION = "Stremio Autoplay for Apple TV HD"
DAEMON_LABEL = "app.stremioorigin.appletv.updater"
DAEMON_PLIST_PATH = f"./Library/LaunchDaemons/{DAEMON_LABEL}.plist"
HELPER_TARGET_PATH = "./usr/libexec/stremio-autoplay-updater"


def daemon_plist() -> str:
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>{DAEMON_LABEL}</string>
  <key>ProgramArguments</key>
  <array>
    <string>/usr/libexec/stremio-autoplay-updater</string>
    <string>--auto</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>StartInterval</key>
  <integer>3600</integer>
  <key>ProcessType</key>
  <string>Background</string>
  <key>AbandonProcessGroup</key>
  <true/>
  <key>ThrottleInterval</key>
  <integer>60</integer>
  <key>StandardOutPath</key>
  <string>/tmp/stremio-autoplay-updater.out.log</string>
  <key>StandardErrorPath</key>
  <string>/tmp/stremio-autoplay-updater.err.log</string>
</dict>
</plist>
"""


def control_file(version: str) -> bytes:
    text = (
        f"Package: {PACKAGE_ID}\n"
        f"Name: {PACKAGE_NAME}\n"
        f"Version: {version}\n"
        f"Architecture: {ARCHITECTURE}\n"
        f"Description: {DESCRIPTION}\n"
        f"Maintainer: {MAINTAINER}\n"
        f"Author: {MAINTAINER}\n"
        "Section: Tweaks\n"
        "Priority: optional\n"
        "Depends: firmware (>= 26.0), uikittools\n"
    )
    return text.encode("utf-8")


POSTINST = f"""#!/bin/sh
mkdir -p /tmp
chown root:wheel /usr/libexec/stremio-autoplay-updater >/dev/null 2>&1 || true
chmod 755 /usr/libexec/stremio-autoplay-updater >/dev/null 2>&1 || true
chown root:wheel /Library/LaunchDaemons/{DAEMON_LABEL}.plist >/dev/null 2>&1 || true
chmod 644 /Library/LaunchDaemons/{DAEMON_LABEL}.plist >/dev/null 2>&1 || true
# On a self-update the helper is still running dpkg and needs to verify the new
# version. Only load the daemon when the job is not loaded; the helper reloads
# it after the install check succeeds.
if ! launchctl print system/{DAEMON_LABEL} >/dev/null 2>&1; then
  launchctl bootstrap system /Library/LaunchDaemons/{DAEMON_LABEL}.plist >/dev/null 2>&1 || launchctl load -w /Library/LaunchDaemons/{DAEMON_LABEL}.plist >/dev/null 2>&1 || true
fi
if command -v uicache >/dev/null 2>&1; then
  uicache -a >/dev/null 2>&1 || true
fi
exit 0
""".encode("utf-8")

POSTRM = f"""#!/bin/sh
launchctl bootout system /Library/LaunchDaemons/{DAEMON_LABEL}.plist >/dev/null 2>&1 || true
launchctl unload -w /Library/LaunchDaemons/{DAEMON_LABEL}.plist >/dev/null 2>&1 || true
if command -v uicache >/dev/null 2>&1; then
  uicache -a >/dev/null 2>&1 || true
fi
exit 0
""".encode("utf-8")


def gzip_bytes(data: bytes) -> bytes:
    out = io.BytesIO()
    with gzip.GzipFile(fileobj=out, mode="wb", mtime=0) as gz:
        gz.write(data)
    return out.getvalue()


def add_bytes(tar: tarfile.TarFile, arcname: str, data: bytes, mode: int) -> None:
    info = tarfile.TarInfo(arcname)
    info.size = len(data)
    info.mode = mode
    info.uid = 0
    info.gid = 0
    info.uname = "root"
    info.gname = "root"
    info.mtime = 0
    tar.addfile(info, io.BytesIO(data))


def make_control_tar_gz(version: str) -> bytes:
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w") as tar:
        add_bytes(tar, "./control", control_file(version), 0o644)
        add_bytes(tar, "./postinst", POSTINST, 0o755)
        add_bytes(tar, "./postrm", POSTRM, 0o755)
    return gzip_bytes(buf.getvalue())


def clean_filter(info: tarfile.TarInfo) -> tarfile.TarInfo:
    info.uid = 0
    info.gid = 0
    info.uname = "root"
    info.gname = "root"
    info.mtime = 0
    base = info.name.rstrip("/").rsplit("/", 1)[-1]
    if info.isdir():
        info.mode = 0o755
    elif base == "StremioAutoplay" or (info.mode & 0o111):
        info.mode = 0o755
    else:
        info.mode = 0o644
    return info


def make_data_tar_gz(app_dir: str, helper_path: str | None = None) -> bytes:
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w") as tar:
        tar.add(app_dir, arcname="./Applications/StremioAutoplay.app", recursive=True, filter=clean_filter)
        if helper_path:
            if not os.path.isfile(helper_path):
                raise SystemExit(f"Updater helper not found: {helper_path}")
            with open(helper_path, "rb") as f:
                add_bytes(tar, HELPER_TARGET_PATH, f.read(), 0o755)
            add_bytes(tar, DAEMON_PLIST_PATH, daemon_plist().encode("utf-8"), 0o644)
    return gzip_bytes(buf.getvalue())


def ar_member(name: str, data: bytes) -> bytes:
    if len(name) > 16:
        raise ValueError(f"ar member name is too long: {name}")
    header = (
        f"{name:<16}"
        f"{0:<12}"
        f"{0:<6}"
        f"{0:<6}"
        f"{'100644':<8}"
        f"{len(data):<10}"
        "`\n"
    ).encode("ascii")
    member = header + data
    if len(data) % 2:
        member += b"\n"
    return member


def build_deb(app_dir: str, version: str, output_path: str, helper_path: str | None = None) -> None:
    control_gz = make_control_tar_gz(version)
    data_gz = make_data_tar_gz(app_dir, helper_path=helper_path)
    deb = b"!<arch>\n"
    deb += ar_member("debian-binary", b"2.0\n")
    deb += ar_member("control.tar.gz", control_gz)
    deb += ar_member("data.tar.gz", data_gz)
    os.makedirs(os.path.dirname(output_path), exist_ok=True)
    with open(output_path, "wb") as f:
        f.write(deb)


def dir_size_bytes(app_dir: str) -> int:
    total = 0
    for root, dirs, files in os.walk(app_dir):
        for name in files:
            path = os.path.join(root, name)
            if os.path.isfile(path) and not os.path.islink(path):
                total += os.path.getsize(path)
    return total


def packages_entry(version: str, deb_path: str, app_dir: str) -> str:
    with open(deb_path, "rb") as f:
        deb_bytes = f.read()
    digest = hashlib.sha256(deb_bytes).hexdigest()
    installed_kb = max(1, (dir_size_bytes(app_dir) + 1023) // 1024)
    return (
        f"Package: {PACKAGE_ID}\n"
        f"Name: {PACKAGE_NAME}\n"
        f"Version: {version}\n"
        f"Architecture: {ARCHITECTURE}\n"
        f"Description: {DESCRIPTION}\n"
        f"Maintainer: {MAINTAINER}\n"
        f"Author: {MAINTAINER}\n"
        "Section: Tweaks\n"
        "Priority: optional\n"
        f"Installed-Size: {installed_kb}\n"
        "Depends: firmware (>= 26.0), uikittools\n"
        f"Filename: debs/{os.path.basename(deb_path)}\n"
        f"Size: {len(deb_bytes)}\n"
        f"SHA256: {digest}\n"
    )


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", required=True, help="Path to StremioAutoplay.app")
    parser.add_argument("--version", required=True)
    parser.add_argument("--out-dir", required=True)
    parser.add_argument("--helper", help="Path to the compiled root updater helper for the .deb")
    args = parser.parse_args()

    app_dir = args.app
    if not os.path.isdir(app_dir):
        raise SystemExit(f"App bundle not found: {app_dir}")
    if not os.path.isfile(os.path.join(app_dir, "StremioAutoplay")):
        raise SystemExit(f"App binary not found inside: {app_dir}")

    if not args.helper:
        raise SystemExit("--helper is required so the .deb includes the background updater")
    if not os.path.isfile(args.helper):
        raise SystemExit(f"Updater helper not found: {args.helper}")

    deb_name = f"stremio-autoplay-tvos_{args.version}_{ARCHITECTURE}.deb"
    deb_path = os.path.join(args.out_dir, "debs", deb_name)
    build_deb(app_dir, args.version, deb_path, helper_path=args.helper)

    packages = packages_entry(args.version, deb_path, app_dir) + "\n"
    os.makedirs(args.out_dir, exist_ok=True)
    packages_path = os.path.join(args.out_dir, "Packages")
    with open(packages_path, "w", encoding="utf-8", newline="\n") as f:
        f.write(packages)
    packages_gz = gzip_bytes(packages.encode("utf-8"))
    with open(os.path.join(args.out_dir, "Packages.gz"), "wb") as f:
        f.write(packages_gz)

    packages_bytes = packages.encode("utf-8")
    release = (
        "Origin: Stremio Autoplay\n"
        "Label: Stremio Autoplay\n"
        "Suite: stable\n"
        "Version: 1.0\n"
        "Codename: tvos\n"
        f"Architectures: {ARCHITECTURE}\n"
        "Components: main\n"
        "Description: Stremio Autoplay for Apple TV HD\n"
        "MD5Sum:\n"
        f" {hashlib.md5(packages_bytes).hexdigest()} {len(packages_bytes)} Packages\n"
        f" {hashlib.md5(packages_gz).hexdigest()} {len(packages_gz)} Packages.gz\n"
        "SHA256:\n"
        f" {hashlib.sha256(packages_bytes).hexdigest()} {len(packages_bytes)} Packages\n"
        f" {hashlib.sha256(packages_gz).hexdigest()} {len(packages_gz)} Packages.gz\n"
    )
    with open(os.path.join(args.out_dir, "Release"), "w", encoding="utf-8", newline="\n") as f:
        f.write(release)

    print(f"Built {deb_path} ({os.path.getsize(deb_path)} bytes)")
    print(f"Included background updater helper: {args.helper}")
    print(packages)
    print(release)


if __name__ == "__main__":
    main()
