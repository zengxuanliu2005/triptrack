#!/usr/bin/python3 -I
"""Manually update an existing TripTrack receiver from signed GitHub Releases."""
import argparse
import base64
import ctypes
import fcntl
import hashlib
import http.client
import io
import json
import os
from pathlib import Path
import re
import socket
import stat
import subprocess
import sys
import tempfile
import time
from urllib.parse import urljoin, urlsplit
import zipfile

ROOT = Path("/opt/triptrack-a")
STATE = Path("/opt/.triptrack-updates")
KEY = Path("/etc/triptrack-a/update-public-key")
OPENSSL = "/usr/bin/openssl"
RELEASES = "https://github.com/zengxuanliu2005/triptrack/releases/"
API = "https://api.github.com/repos/zengxuanliu2005/triptrack/releases/"
HOSTS = {"github.com", "api.github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"}
LIMIT = 2 * 1024 * 1024
MODULES = "budget candidate cases inbox model_job public_text review_job store tickets wake"
FILES = {"check.py", "capture.schema.json", "expense.schema.json"} | {
    f"receiver/{name}.py" for name in MODULES.split()
}
LOCAL = {"receiver/" + name for name in ("enroll.sh", "qa_remote.py", "sample.py", "sender.py")}


class Refused(Exception):
    """Only fixed, safe-to-print messages go to the operator."""


def require(ok, message):
    if not ok:
        raise Refused(message)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def archive(files):
    """One reproducible ZIP representation, with stored regular files only."""
    require(files.keys() == FILES, "文件清单不匹配")
    out = io.BytesIO()
    with zipfile.ZipFile(out, "w") as z:
        for name in sorted(FILES):
            info = zipfile.ZipInfo(name, date_time=(2020, 1, 1, 0, 0, 0))
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            z.writestr(info, files[name])
    return out.getvalue()


def unpack(raw, asset):
    require(len(raw) == asset["size"] and sha(raw) == asset["sha256"], "安装包长度或摘要错误")
    with zipfile.ZipFile(io.BytesIO(raw)) as z:
        require(sorted(z.namelist()) == sorted(FILES), "安装包文件清单错误")
        require(sum(info.file_size for info in z.infolist()) <= LIMIT, "安装包超限")
        for info in z.infolist():
            require(info.filename == info.orig_filename and info.compress_type == zipfile.ZIP_STORED
                    and info.external_attr >> 16 == 0o100644 and not info.flag_bits,
                    "安装包包含不允许的成员")
        files = {name: z.read(name) for name in FILES}
    require(archive(files) == raw, "安装包格式不一致")
    for name, data in files.items():
        if name.endswith(".py"):
            compile(data, name, "exec")  # Never import or run new receiver code as root.
        else:
            require(json.loads(data).get("type") == "object", "无效的校验规则")
    return files


def download(url, limit):
    for _ in range(5):
        parts = urlsplit(url)
        host = parts.netloc
        require(parts.scheme == "https" and host in HOSTS and not parts.fragment
                and "\\" not in url and all(32 < ord(c) < 127 for c in url)
                and (host != "github.com" or url.startswith(RELEASES))
                and (host != "api.github.com" or (url.startswith(API)
                     and re.fullmatch(r"(?:latest|assets/[1-9][0-9]{0,18})", url[len(API):]))), "拒绝非发布地址")
        path = parts.path + ("?" + parts.query if parts.query else "")
        conn = http.client.HTTPSConnection(host, timeout=12)
        try:
            headers = {"User-Agent": "TripTrack-Updater/1"}
            if host == "api.github.com":
                headers["Accept"] = ("application/octet-stream" if url.startswith(API+"assets/")
                                     else "application/vnd.github+json")
            conn.request("GET", path, headers=headers)
            response = conn.getresponse()
            if response.status in (301, 302, 303, 307, 308):
                target = response.getheader("Location")
                require(target, "下载重定向不完整")
                url = urljoin(url, target)
                continue
            if response.status in (403, 408, 429, 500, 502, 503, 504):
                raise ConnectionError("发布接口临时不可用")
            require(response.status == 200 and response.getheader("Content-Encoding", "identity")
                    == "identity", "无法下载发布文件")
            data = response.read(limit + 1)
            require(0 < len(data) <= limit, "发布文件长度异常")
            return data
        finally:
            conn.close()
    raise Refused("下载重定向过多")


def unique(pairs):
    require(len(dict(pairs)) == len(pairs), "JSON 字段重复")
    return dict(pairs)


def authenticate(raw, signature, key):
    sig = base64.b64decode(signature.strip(), validate=True)
    public = base64.b64decode(key.strip(), validate=True)
    require(len(public) == 32 and len(sig) == 64, "公钥或签名长度错误")
    with tempfile.TemporaryDirectory(dir=STATE) as tmp:
        path = Path(tmp)
        # SubjectPublicKeyInfo for Ed25519 (RFC 8410), followed by the 32 raw key bytes.
        (path / "key").write_bytes(bytes.fromhex("302a300506032b6570032100") + public)
        (path / "sig").write_bytes(sig)
        (path / "manifest").write_bytes(raw)
        result = subprocess.run([OPENSSL, "pkeyutl", "-verify", "-pubin", "-inkey", "key",
                                 "-keyform", "DER", "-rawin", "-in", "manifest", "-sigfile", "sig"],
                                cwd=tmp, env={}, capture_output=True, timeout=10)
        require(result.returncode == 0, "发布清单签名无效")


TRANSPORT_ERRORS = (TimeoutError, ConnectionError, socket.gaierror, http.client.IncompleteRead)


def catalog():
    # Discover a single tag for this run. Do not accept URLs from release metadata.
    try:
        raw = download(API + "latest", LIMIT)
    except TRANSPORT_ERRORS:
        return None, {}
    meta = json.loads(raw.decode("utf-8"), object_pairs_hook=unique)
    tag = meta.get("tag_name")
    require(meta.get("draft") is False and meta.get("prerelease") is False and isinstance(tag,str)
            and re.fullmatch(r"v[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}-build\.[0-9]{1,10}", tag),
            "发布元数据不是稳定版本")
    ids = {}
    for row in meta["assets"]:
        if row.get("state") != "uploaded":
            continue
        name, number = row["name"], row["id"]
        require(type(number) is int and 0 < number < 10**19 and name not in ids, "发布资产编号无效")
        ids[name] = number
    return tag, ids


def sources(tag, ids, name):
    if tag is None:
        return (RELEASES + "latest/download/" + name,)
    require(name in ids, "指定版本缺少发布文件")
    return (RELEASES + f"download/{tag}/{name}", API + f"assets/{ids[name]}")


def fetch(urls, limit):
    try:
        return download(urls[0], limit)
    except TRANSPORT_ERRORS:
        if len(urls) < 2:
            raise
        return download(urls[1], limit)


def latest():
    key = read_file(KEY)
    selected, ids = catalog()
    raw = fetch(sources(selected, ids, "TripTrack-update.json"), 65536)
    authenticate(raw, fetch(sources(selected, ids, "TripTrack-update.sig"), 256), key)
    obj = json.loads(raw.decode("utf8"), object_pairs_hook=unique)
    require(type(obj["format"]) is int and obj["format"] == 1 and obj["product"] == "TripTrack",
            "不支持的发布清单")
    version, build = obj["version"], obj["build"]
    require(re.fullmatch(r"(?:0|[1-9][0-9]{0,5})(?:\.(?:0|[1-9][0-9]{0,5})){2}", version)
            and type(build) is int and 16 <= build <= 2147483647
            and parts(version) >= (0, 8, 2), "无效或过早的发布版本")
    tag = f"v{version}-build.{build}"
    require(selected is None or selected == tag, "签名清单与发布标签不一致")
    name = f"TripTrack-Server-{version}-{build}.zip"
    asset = obj["assets"]["server"]
    require(obj["tag"] == tag and asset["name"] == name and type(asset["size"]) is int
            and 0 < asset["size"] <= LIMIT and re.fullmatch("[0-9a-f]{64}", asset["sha256"]),
            "服务器制品与版本不符")
    release = {"version": version, "build": build, "sha256": asset["sha256"]}
    urls = sources(tag, ids, name) if selected else (RELEASES + "download/" + tag + "/" + name,)
    return release, asset, urls


def parts(version):
    return tuple(map(int, version.split(".")))


def trusted(path, directory=False):
    meta = path.lstat()
    valid = stat.S_ISDIR(meta.st_mode) if directory else (
        stat.S_ISREG(meta.st_mode) and meta.st_nlink == 1 and meta.st_size <= LIMIT)
    require(valid and meta.st_uid == os.geteuid() and not meta.st_mode & 0o7022,
            "本地文件类型、属主或权限异常")
    return meta


def read_file(path):
    trusted(path)
    with os.fdopen(os.open(path, os.O_RDONLY | os.O_NOFOLLOW), "rb") as stream:
        return stream.read()


def sync_dir(path):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_DIRECTORY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def write_file(path, data, mode):
    with path.open("xb") as stream:
        stream.write(data)
        stream.flush()
        os.fchmod(stream.fileno(), mode)
        os.fsync(stream.fileno())


def snapshot(root):
    # The installation has only two directories. Never copy arbitrary local data.
    tree = hashlib.sha256()
    names = set()
    for directory in (root, root / "receiver"):
        meta = trusted(directory, directory=True)
        tree.update(f"{meta.st_ino}:{meta.st_mode}:".encode())
        for path in directory.iterdir():
            if path != root / "receiver":
                names.add(path.relative_to(root).as_posix())
    require(FILES <= names <= FILES | LOCAL, "现有安装的文件清单异常")
    for name in sorted(names):
        path = root / name
        mode = trusted(path).st_mode
        tree.update(f"{name}:{mode}:{sha(read_file(path))}".encode())
    return tree.hexdigest()


def prepare(files):
    stage = Path(tempfile.mkdtemp(prefix="slot-", dir=STATE))
    (stage / "receiver").mkdir()
    for name, data in files.items():
        write_file(stage / name, data, 0o644)
    for name in LOCAL:
        path = ROOT / name
        if os.path.lexists(path):
            write_file(stage / name, read_file(path), stat.S_IMODE(trusted(path).st_mode))
    for directory in (stage / "receiver", stage):
        directory.chmod(0o755)
        sync_dir(directory)
    sync_dir(STATE)
    return stage


def exchange(other):
    # RENAME_EXCHANGE: both names always exist, including across crashes.
    libc = ctypes.CDLL(None, use_errno=True)
    result = libc.renameat2(-100, os.fsencode(ROOT), -100, os.fsencode(other), 2)
    if result:
        raise OSError(ctypes.get_errno(), "renameat2")
    sync_dir(ROOT.parent)
    sync_dir(STATE)


def systemctl(*args):
    return subprocess.run(["/usr/bin/systemctl", *args], capture_output=True, timeout=40,
                          env={"PATH": "/usr/sbin:/usr/bin"})


def idle():
    result = systemctl("show", "-p", "ActiveState", "--value", "tt-inbox-weekly.service")
    require(result.returncode == 0 and result.stdout.strip() == b"inactive", "周检未空闲")


def health(restart):
    if restart:
        require(systemctl("restart", "tt-inbox.service").returncode == 0, "收件服务重启失败")
        time.sleep(1)
    for unit in ("tt-inbox.service", "tt-inbox.socket", "tt-inbox-weekly.timer"):
        require(systemctl("is-active", "--quiet", unit).returncode == 0, "收件服务、套接字或定时器异常")
    # parse() rejects this before enqueue(), without creating a job or loading credentials.
    with socket.socket(socket.AF_UNIX) as client:
        client.settimeout(5)
        client.connect("/run/tt-inbox.sock")
        client.sendall(b"?")
        client.shutdown(socket.SHUT_WR)
        require(client.recv(9, socket.MSG_WAITALL) == b"rejected\n", "本地收件探针失败")


def save(state):
    with tempfile.NamedTemporaryFile(dir=STATE, delete=False) as stream:
        stream.write(json.dumps(state, sort_keys=True).encode())
        stream.flush()
        os.fsync(stream.fileno())
    os.replace(stream.name, STATE / "state.json")
    sync_dir(STATE)


def slot(name):
    require(re.fullmatch(r"slot-[a-z0-9_]+", name), "备份路径错误")
    return STATE / name


def recover(state):
    other = slot(state["pending"]["slot"])
    before, after = state["current"]["id"], state["pending"]["id"]
    pair = snapshot(ROOT), snapshot(other)
    require(pair in ((before, after), (after, before)), "切换中断且文件已变化，请人工核对")
    if pair == (after, before):
        exchange(other)
    health(True)
    require(snapshot(ROOT) == before, "恢复后校验失败")
    save({k: v for k, v in state.items() if k != "pending"})


def activate(state, target, high, rollback=False):
    other = slot(target["slot"])
    idle()
    require(snapshot(ROOT) == state["current"]["id"] and snapshot(other) == target["id"],
            "安装或备份有变化，停止切换")
    pending = dict(state, pending=target)
    save(pending)
    try:
        exchange(other)
        health(True)
        require(snapshot(ROOT) == target["id"], "启动后文件校验失败")
    except (Exception, KeyboardInterrupt):
        try:
            recover(pending)
        except (Exception, KeyboardInterrupt):
            raise Refused("切换和自动恢复未完成，请检查服务后执行 rollback") from None
        raise Refused("切换失败，已恢复原版本并复查服务") from None
    current = {"id": target["id"], "release": target["release"]}
    previous = None if rollback else dict(state["current"], slot=other.name)
    save(dict(current=current, previous=previous, high=high))


def label(release):
    return f'{release["version"]} (Build {release["build"]})' if release else "原部署"


def run(action):
    path = STATE / "state.json"
    if os.path.lexists(path):
        state = json.loads(read_file(path), object_pairs_hook=unique)
    else:
        require(not any(STATE.glob("slot-*")), "缺少更新记录，请人工核对")
        state = dict(current={"id": snapshot(ROOT), "release": None}, previous=None, high=None)
    if "pending" in state:
        require(action == "rollback", "上次切换中断，请先执行 rollback")
        recover(state)
        return "已恢复中断前的安装"
    require(snapshot(ROOT) == state["current"]["id"], "当前文件与更新记录不符")
    if action == "rollback":
        target = state["previous"]
        require(target is not None, "没有可回退的版本")
        activate(state, target, state["high"], rollback=True)
        return "已回退至 " + label(target["release"])

    release, asset, urls = latest()
    high = state["high"]
    if high:
        require(release == high or (release["build"] > high["build"]
                                    and parts(release["version"]) >= parts(high["version"])),
                "拒绝降级或替换已发布的构建")
    current = state["current"]["release"]
    if current == release:
        health(False)
        return "已是最新版本 " + label(current)
    if action == "check":
        return f"当前 {label(current)}，可更新至 {label(release)}"
    require(action == "update", "未知操作")
    files = unpack(fetch(urls, asset["size"]), asset)
    health(False)
    if not os.path.lexists(path):
        save(state)
    stage = prepare(files)
    activate(state, dict(id=snapshot(stage), release=release, slot=stage.name), release)
    return "已更新至 " + label(release)


def locked(action):
    fd = os.open(STATE, os.O_DIRECTORY | os.O_NOFOLLOW | os.O_RDONLY)
    try:
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise Refused("另一个更新操作正在运行") from None
        return run(action)
    finally:
        os.close(fd)


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("action", choices=["check", "update", "rollback"])
    args = parser.parse_args()
    os.umask(0o077)
    require(sys.platform == "linux" and os.geteuid() == 0, "请在现有 Linux 接收器上以 root 运行")
    trusted(ROOT.parent, directory=True)
    if args.action != "rollback":
        trusted(KEY.parent, directory=True)
    STATE.mkdir(mode=0o700, exist_ok=True)
    require(stat.S_IMODE(trusted(STATE, directory=True).st_mode) == 0o700, "更新目录权限异常")
    print(locked(args.action))


if __name__ == "__main__":
    try:
        main()
    except Refused as exc:
        sys.exit(str(exc))
    except (Exception, KeyboardInterrupt) as exc:
        # Do not expose redirect URLs, credentials or local paths from exceptions.
        sys.exit(f"未完成操作 ({type(exc).__name__})，请用 check 核对当前状态")
