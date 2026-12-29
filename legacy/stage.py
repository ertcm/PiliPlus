"""Stage Legacy artifacts locally. Never change public feeds or upload files."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "legacy/build"
CERT = "976f3d74661037c57df699d317cc519d83a2ec3d0164c182e3c0507709f99367"
FFMPEG = "d1406dea139dba8b99409d78222272fe25fe30cc5dad7e11c70874f45e4ed17f"
PACKAGE = "com.example.piliplus.tv.legacy"
ABIS = {"armeabi-v7a", "arm64-v8a", "x86", "x86_64"}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def check_apk(apk, tools, version, code):
    def run(tool, *args):
        return subprocess.check_output([str(tools / tool), *args, str(apk)],
                                       encoding="utf8", errors="replace")
    info = run("aapt.exe" if os.name == "nt" else "aapt", "dump", "badging")
    require(info.startswith(f"package: name='{PACKAGE}' versionCode='{code}' versionName='{version}' "),
            "Wrong package or version")
    require("sdkVersion:'14'" in info.splitlines() and "application-debuggable" not in info,
            "Unexpected minSdk or debuggable application")
    abi = re.search(r"^native-code: (.+)", info, re.M)
    require(abi and set(abi[1].replace("'", "").split()) == ABIS, "Wrong ABI set")
    signature = run("apksigner.bat" if os.name == "nt" else "apksigner",
                    "verify", "--verbose", "--print-certs")
    require(f"Signer #1 certificate SHA-256 digest: {CERT}" in signature.splitlines()
            and "Number of signers: 1" in signature.splitlines(), "Unexpected signer")
    for v in (1, 2):
        require(re.search(rf"Verified using v{v} scheme .*: true", signature), "Missing signature")
    with zipfile.ZipFile(apk) as z:
        require(z.testzip() is None, "Damaged APK")
        for abi in ABIS:
            for lib in ("libpili_compat.so", "libconscrypt_jni.so"):
                require(z.getinfo(f"lib/{abi}/{lib}").file_size > 0, f"Missing {abi}/{lib}")


def source_bundle(dest, ffmpeg):
    archive = "third_party/ffmpeg-7.1.6.tar.xz"
    if ffmpeg.suffix == ".zip":
        with zipfile.ZipFile(ffmpeg) as z:
            raw = z.read(archive)
    else:
        raw = ffmpeg.read_bytes()
    require(digest(raw) == FFMPEG, "Unexpected FFmpeg source")
    names = ["LICENSE", "README.md", "TV.md", "pubspec.yaml", "docs/tv-compatibility.md",
             "legacy/.gitignore", "legacy/build.gradle", "legacy/settings.gradle",
             "legacy/gradle.properties", "legacy/README.md", "legacy/PARITY.md",
             "legacy/stage.py", "android/app/src/main/res/drawable/tv_banner.xml"]
    for pattern in ("legacy/src/**/*.java", "legacy/src/**/*.xml", "legacy/src/**/*.txt",
                    "legacy/native/*.c", "legacy/native/*.sh", "assets/tv/trust/*.pem",
                    "android/app/src/main/res/mipmap-*dpi/ic_launcher.png"):
        names.extend(p.relative_to(ROOT).as_posix() for p in ROOT.glob(pattern))
    with zipfile.ZipFile(dest, "w", zipfile.ZIP_DEFLATED) as z:
        for name in sorted(set(names)):
            path = ROOT / name
            require(path.resolve() == path.absolute(), "Unexpected symbolic link")
            z.write(path, name)
        z.writestr(archive, raw, compress_type=zipfile.ZIP_STORED)
        z.writestr("BUILD.txt", "See legacy/README.md. Set FFMPEG_ARCHIVE to the absolute path of "
                   "third_party/ffmpeg-7.1.6.tar.xz before running legacy/native/build.sh.\n")
    with zipfile.ZipFile(dest) as z:
        require(z.testzip() is None and "legacy/native/decoder.c" in z.namelist(), "Damaged sources")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--tools", required=True, type=Path)
    parser.add_argument("--ffmpeg", required=True, type=Path)
    parser.add_argument("--notes", required=True)
    args = parser.parse_args()
    props = (ROOT / "legacy/gradle.properties").read_text("utf8")
    versions = re.findall(r"^legacyVersion=(.*)$", props, re.M)
    require(len(versions) == 1 and re.fullmatch(
        r"[1-9][0-9]?\.(0|[1-9][0-9]?)\.(0|[1-9][0-9]{0,4})", versions[0]),
        "Invalid legacyVersion in legacy/gradle.properties")
    version = versions[0]
    major, minor, patch = map(int, version.split("."))
    require(1 <= major <= 99 and minor <= 99 and patch <= 99999, "Unsupported version")
    code = major * 10000000 + minor * 100000 + patch
    base = f"PiliPlus-TV-{version}-Legacy"
    parent = BUILD / "candidates"
    parent.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=parent) as tmp:
        work = Path(tmp)
        apk = work / (base + ".apk")
        shutil.copyfile(BUILD / "outputs/apk/release/piliplus-tv-legacy-release.apk", apk)
        check_apk(apk, args.tools, version, code)
        source = work / (base + "-Source.zip")
        source_bundle(source, args.ffmpeg)
        sha = digest(apk.read_bytes())
        feed = dict(package=PACKAGE, versionName=version, versionCode=code,
                    size=apk.stat().st_size, sha256=sha, notes=args.notes)
        payload = json.dumps(feed, ensure_ascii=False, indent=2) + "\n"
        require(len(payload.encode()) <= 32768, "Oversize manifest")
        for name in ("tv-legacy.json", "tv-legacy-gitee.json"):
            (work / name).write_text(payload, encoding="utf8")
        sums = f"{sha}  {apk.name}\n"
        (work / (apk.name + ".sha256")).write_text(sums, encoding="ascii")
        (work / "SHA256SUMS-Legacy.txt").write_text(
            sums + f"{digest(source.read_bytes())}  {source.name}\n", encoding="ascii")
        target = parent / (base + "-" + sha[:12])
        require(not target.exists(), f"Already staged: {target}")
        work.rename(target)
        print(target)


if __name__ == "__main__":
    main()
