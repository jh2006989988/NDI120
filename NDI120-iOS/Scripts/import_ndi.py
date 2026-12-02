#!/usr/bin/env python3
"""Import official SDK headers and a verified iOS device arm64 archive on macOS."""
import argparse
from datetime import datetime
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


def run(*arguments):
    return subprocess.run(arguments, check=True, capture_output=True, text=True).stdout


def validate_archive(library):
    architectures = run("xcrun", "lipo", "-archs", str(library)).split()
    if "arm64" not in architectures:
        raise ValueError("静态库缺少 arm64：" + str(library))
    with tempfile.TemporaryDirectory(prefix="ndi120-sdk-") as temporary:
        temporary = Path(temporary)
        thin = temporary / "libndi.a"
        if len(architectures) > 1:
            run("xcrun", "lipo", str(library), "-thin", "arm64", "-output", str(thin))
        else:
            shutil.copy2(library, thin)
        members = run("xcrun", "ar", "-t", str(thin)).splitlines()
        members = [m for m in members if m.endswith(".o")]
        if not members:
            raise ValueError("静态库中没有可检查的平台目标文件：" + str(library))
        object_file = temporary / "ndi-platform.o"
        result = subprocess.run(["xcrun", "ar", "-p", str(thin), members[0]], check=True, capture_output=True)
        object_file.write_bytes(result.stdout)
        commands = run("xcrun", "otool", "-l", str(object_file))
        # LC_BUILD_VERSION platform 2 / IOS is a device object; platform 7 is iOS Simulator.
        import re
        valid = ("LC_VERSION_MIN_IPHONEOS" in commands
                 or re.search(r"\bplatform\s+(?:2|IOS)\s", commands) is not None)
        if not valid:
            raise ValueError("静态库目标平台不是 iOS device：" + str(library))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sdk", type=Path)
    parser.add_argument("--library", type=Path, help="SDK 包含多个库时明确指定 iOS device 静态库")
    args = parser.parse_args()
    if sys.platform != "darwin":
        parser.error("请在安装 Xcode 27 或更新版本的 Mac 上运行导入检查。")
    sdk = args.sdk.expanduser().resolve(strict=True)
    headers = list(sdk.rglob("Processing.NDI.Lib.h"))
    if len(headers) != 1:
        parser.error("请把 sdk 参数指向只包含一组 iOS SDK 头文件的解压目录。")
    if args.library:
        candidates = [args.library.expanduser().resolve(strict=True)]
    else:
        candidates = [p for p in sdk.rglob("*.a") if "ndi" in p.name.lower()
                      and any(w in str(p).lower() for w in ("ios", "iphone"))
                      and not any(w in str(p).lower() for w in ("simulator", "iphonesimulator", "x86"))]
    verified, rejected = [], []
    for library in candidates:
        try:
            validate_archive(library)
            verified.append(library)
        except (ValueError, subprocess.CalledProcessError) as error:
            rejected.append(str(error))
    if len(verified) != 1:
        parser.error("需选定一个官方 iOS device arm64 静态库；可用 --library 指定。\n" + "\n".join(rejected))
    root = Path(__file__).resolve().parents[1]
    destination = root / "Vendor/NDI"
    if (destination / "include/Processing.NDI.Lib.h").exists() or (destination / "lib/iPhoneOS/libndi.a").exists():
        backup = root / "work/backups" / ("NDI-" + datetime.now().strftime("%Y%m%d-%H%M%S-%f"))
        backup.parent.mkdir(parents=True, exist_ok=True)
        shutil.copytree(destination, backup)
        print("Backup:", backup)
    header_directory = destination / "include"
    header_directory.mkdir(parents=True, exist_ok=True)
    # Copy related subdirectories too; some releases use relative includes.
    shutil.copytree(headers[0].parent, header_directory, dirs_exist_ok=True)
    library_directory = destination / "lib/iPhoneOS"
    library_directory.mkdir(parents=True, exist_ok=True)
    shutil.copy2(verified[0], library_directory / "libndi.a")
    print("Imported official headers:", headers[0].parent)
    print("Imported device archive:", verified[0])
    print("Keep the official SDK license and redistributable notices with your release.")


if __name__ == "__main__":
    main()
