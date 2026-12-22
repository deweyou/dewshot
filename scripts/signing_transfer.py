"""Offline transfer of the two identities used for DewShot website releases."""
import argparse
from contextlib import contextmanager
import getpass
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import warnings

ROOT = Path(__file__).resolve().parents[1]
APP = Path("/Applications/DewShot.app")
FEED = ROOT / "website/public/updates/appcast.xml"
BIN = ROOT / ".build/artifacts/sparkle/Sparkle/bin"
ACCOUNT = "dewshot-website"
DEFAULT_IMAGE = Path.home() / "Downloads/DewShot Signing.dmg"
REQUIREMENT = ('anchor apple generic and identifier "dev.deweyou.dewshot" and '
               'certificate leaf[subject.OU] = "6JKX7TG2AN" and '
               'certificate leaf[field.1.2.840.113635.100.6.1.13] exists')


def run(*args, data=None, quiet=False):
    # A malformed Sparkle key can be echoed in a tool error. Suppress those diagnostics.
    return subprocess.run(args, input=data, stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL if quiet else None, check=True).stdout


def password(label, confirm):
    # Never fall back to echoing a password when launched without a terminal.
    warnings.simplefilter("error", getpass.GetPassWarning)
    value = getpass.getpass(f"{label}密码（输入不显示）: ")
    if not value or "\0" in value or (confirm and value != getpass.getpass("再次输入: ")):
        raise ValueError("密码不能为空，两次输入必须一致。")
    return value.encode()


@contextmanager
def mounted(image, secret, readonly):
    info = plistlib.loads(run("hdiutil", "isencrypted", "-plist", image))
    if info.get("encrypted") is not True:
        raise ValueError("拒绝使用未加密的映像。")
    # Never recursively remove a path that could still be mounted.
    mount = Path(tempfile.mkdtemp(prefix="dewshot-signing-")).resolve()
    try:
        run("hdiutil", "attach", "-stdinpass", "-nobrowse", "-noautoopen", "-owners", "on",
            "-readonly" if readonly else "-readwrite", "-mountpoint", mount, image,
            data=secret + b"\0")
        if not os.path.ismount(mount):
            raise ValueError("未找到独立挂载点，已停止。")
        yield mount
    finally:
        if os.path.ismount(mount):
            print("正在卸载", mount, flush=True)
            run("hdiutil", "detach", mount)
        mount.rmdir()


def existing_key():
    lookup = subprocess.run(["security", "find-generic-password", "-s",
                             "https://sparkle-project.org", "-a", ACCOUNT],
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if lookup.returncode == 44:  # errSecItemNotFound
        return None
    lookup.check_returncode()
    return run(BIN / "generate_keys", "--account", ACCOUNT, "-p", quiet=True).decode().strip()


def verify_sparkle(key):
    try:
        run(BIN / "sign_update", "--ed-key-file", key, "--verify", FEED, quiet=True)
    except subprocess.CalledProcessError:
        raise ValueError("Sparkle 备份不能验证仓库里的正式 appcast，未继续。") from None


def transfer(image, backup, helper, cert, expected):
    current = existing_key()
    if current is not None and current != expected:
        raise ValueError("现有 Sparkle 公钥与官网版不同，拒绝覆盖。")
    if backup:
        try:
            run(helper, "check", cert, "-")
        except subprocess.CalledProcessError:
            raise ValueError("找不到签署当前官网版的 Developer ID 和私钥，请在原发布 Mac 上运行。") from None
        if not current:
            raise ValueError("未找到 dewshot-website 密钥，请在原发布 Mac 上运行。")
        run(BIN / "sign_update", "--account", ACCOUNT, "--verify", FEED, quiet=True)
        print("请将映像和 .p12 的两个不同密码分别保存在 Apple「密码」中。")
    disk_password = password("加密映像", backup)
    if backup:
        wrap = password("Developer ID .p12", True)
        if wrap == disk_password:
            raise ValueError("请为 .p12 设置单独的密码。")
        run("hdiutil", "create", "-size", "16m", "-fs", "HFS+", "-volname", "DewShot Signing",
            "-nospotlight", "-encryption", "AES-256", "-stdinpass", image, data=disk_password + b"\0")
    with mounted(image, disk_password, readonly=not backup) as volume:
        key = volume / "sparkle.key"
        p12 = volume / "Developer-ID.p12"
        if backup:
            run(helper, "backup", cert, p12, data=wrap)
            run(BIN / "generate_keys", "--account", ACCOUNT, "-x", key, quiet=True)
            verify_sparkle(key)
        else:
            for path in (key, p12):
                if path.is_symlink() or not path.is_file() or path.stat().st_size > 1024 * 1024:
                    raise ValueError(f"备份内容无效：{path.name}")
            verify_sparkle(key)
            wrap = password("Developer ID .p12", False)
            run(helper, "restore", cert, p12, data=wrap)
            if current is None:
                run(BIN / "generate_keys", "--account", ACCOUNT, "-f", key, quiet=True)
            if existing_key() != expected:
                raise ValueError("恢复后 Sparkle 公钥与官网版不符。")
            run(BIN / "sign_update", "--account", ACCOUNT, "--verify", FEED, quiet=True)
            run(helper, "check", cert, "-")
            identities = run("security", "find-identity", "-v", "-p", "codesigning")
            if b"Developer ID Application: Dewey Ou (6JKX7TG2AN)" not in identities:
                raise ValueError("请检查 Developer ID 有效期和 Apple 中间证书。")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["backup", "restore"])
    parser.add_argument("image", nargs="?", type=Path, default=DEFAULT_IMAGE,
                        help="加密映像路径，默认 ~/Downloads/DewShot Signing.dmg")
    args = parser.parse_args()
    os.umask(0o077)
    os.environ["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
    image = args.image.expanduser().absolute()
    backup = args.mode == "backup"
    if ROOT == image.resolve() or ROOT in image.resolve().parents:
        parser.error("请把备份保存在仓库以外的目录。")
    if image.suffix != ".dmg" or image.is_symlink() or (image.exists() if backup else not image.is_file()):
        parser.error("请指定 .dmg 文件。备份不会覆盖已有文件，恢复需要现有映像。")
    if not (BIN / "generate_keys").is_file() or not (BIN / "sign_update").is_file():
        raise ValueError("缺少 Sparkle 工具，请在项目根目录运行 swift package resolve。")
    run("codesign", "--verify", "--deep", "--strict", "-R=" + REQUIREMENT, APP)
    with (APP / "Contents/Info.plist").open("rb") as f:
        expected = plistlib.load(f)["SUPublicEDKey"]
    with tempfile.TemporaryDirectory() as directory:
        helper = Path(directory) / "identity"
        run("codesign", "-d", "--extract-certificates=" + directory + "/cert", APP)
        run("xcrun", "clang", "-fobjc-arc", "-mmacosx-version-min=15.0", "-framework", "Foundation",
            "-framework", "Security", ROOT / "scripts/signing-identity.m", "-o", helper)
        transfer(image, backup, helper, Path(directory) / "cert0", expected)
    if backup:
        print(f"备份已验证并卸载：{image}\n只传输这个加密映像。")
    else:
        print("Developer ID 和 Sparkle 已核验。公证凭据需在本机单独配置。")


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(f"签名迁移未完成，请检查 {Path(error.cmd[0]).name} 的授权和输入（退出码 {error.returncode}）。")
    except (ValueError, OSError, KeyError, EOFError, KeyboardInterrupt, getpass.GetPassWarning) as error:
        sys.exit(f"签名迁移未完成：{error}")
