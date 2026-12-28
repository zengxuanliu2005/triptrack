"""Read-only verification of a single capture or batch of emergency drafts (Python 3.9+)."""
import argparse
from contextlib import contextmanager
from datetime import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import sqlite3
import stat
import subprocess
import sys
import tempfile
from urllib.parse import urlsplit
import zipfile

HERE = Path(__file__).resolve().parent
CAPTURE, EXPENSE = [json.loads((HERE / (k + ".schema.json")).read_text(encoding="utf8"))
                    for k in ("capture", "expense")]
UUID = re.compile(CAPTURE["properties"]["captureId"]["pattern"])
MAX_JSON = 2 * 1024 * 1024
DATALESS = getattr(stat, "SF_DATALESS", 0x40000000)


class Pending(Exception):
    """Incomplete or temporarily unavailable. Never acknowledge."""


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def metadata(s):
    if getattr(s, "st_flags", 0) & DATALESS:
        raise Pending("iCloud placeholder")
    return (s.st_dev, s.st_ino, s.st_size, s.st_mtime_ns, s.st_ctime_ns)


def plain(path):
    require(not path.is_symlink() and Path(os.path.abspath(path)) == path.resolve(strict=False), "unsafe path")
    state = path.stat()
    require(stat.S_ISREG(state.st_mode), "not a regular file")
    if not state.st_size:
        raise Pending("empty file")
    return metadata(state)


@contextmanager
def reader(path):
    before = plain(path)
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    with os.fdopen(fd, "rb") as file:
        if metadata(os.fstat(fd)) != before:
            raise Pending("changed before reading")
        yield file
        if metadata(os.fstat(fd)) != before or plain(path) != before:
            raise Pending("changed while reading")


def pairs(items):
    result = dict(items)
    require(len(result) == len(items), "duplicate JSON keys")
    return result


def parse(path):
    with reader(path) as file:
        raw = file.read(MAX_JSON + 1)
    require(len(raw) <= MAX_JSON, "oversized JSON")
    obj = json.loads(raw.decode("utf-8"), object_pairs_hook=pairs)
    require(type(obj) is dict, "expected JSON object")
    return obj


def fields(obj, schema):
    """Check primitive field constraints. Relational checks follow in the two readers."""
    require(type(obj) is dict and set(schema["required"]) <= obj.keys() <= schema["properties"].keys(),
            "unexpected or missing fields")
    for name, value in obj.items():
        spec = schema["properties"][name]
        if "$ref" in spec:
            spec = CAPTURE["$defs"]["local"]
        if "const" in spec:
            require(type(value) is int and value == spec["const"], "unsupported version")
        elif "enum" in spec:
            require(value in spec["enum"], name)
        elif spec["type"] == "integer":
            require(type(value) is int and spec["minimum"] <= value <= spec["maximum"], name)
        elif spec["type"] == "array":
            require(type(value) is list and spec["minItems"] <= len(value) <= spec["maxItems"], name)
        else:
            require(isinstance(value, str) and spec.get("minLength", 0) <= len(value) <= spec.get("maxLength", MAX_JSON), name)
            value.encode("utf-8")
            if "pattern" in spec:
                require(re.fullmatch(spec["pattern"], value), name)
            if spec.get("format") == "uuid":
                require(UUID.fullmatch(value), name)
            if spec.get("format") == "date-time":
                datetime.fromisoformat(value)


URL = re.compile(r'https?://[^\s<>"，。；]+', re.I)


def hosts(text):
    sources = {"xiaohongshu.com": "小红书", "xhslink.com": "小红书", "douyin.com": "抖音",
               "mp.weixin.qq.com": "公众号", "channels.weixin.qq.com": "视频号",
               "amap.com": "高德", "autonavi.com": "高德"}
    for link in URL.findall(text):
        try:
            host = (urlsplit(link).hostname or "").lower()
        except ValueError:
            continue
        for domain, source in sources.items():
            if host == domain or host.endswith("." + domain):
                yield source


def read_item(path, item):
    """Selected, verified materials only. Never fetch URLs or interpret content as commands."""
    suffix = path.suffix.lower()
    result = {"path": str(path), "index": item["index"], "sha256": item["sha256"], "content": "file"}
    if suffix in (".png", ".jpg", ".jpeg", ".heic", ".webp", ".gif"):
        result["content"] = "image"
    elif suffix in (".mov", ".mp4", ".m4v"):
        result["content"] = "video"
    elif suffix == ".txt":
        with reader(path) as file:
            raw = file.read(65536)
        text = raw.decode("utf-8", "replace")
        result.update(content="link-only" if URL.fullmatch(text.strip()) else "text",
                      text=text, truncated=len(raw) < item["bytes"], urls=URL.findall(text))
    elif suffix == ".pdf":
        result["content"] = "pdf-file"
        tool = shutil.which("pdftotext")
        if tool:
            try:
                with reader(path) as file:
                    pdf = subprocess.run([tool, "-f", "1", "-l", "3", "-", "-"], stdin=file,
                                         capture_output=True, timeout=10)
                text = pdf.stdout[:65536].decode("utf-8", "replace").strip()
                if not pdf.returncode and text:
                    result.update(content="pdf-text-preview", text=text, pageLimit=3)
            except (OSError, subprocess.TimeoutExpired):
                pass
    return result


def capture(folder, read=False):
    folder = Path(folder)
    require(not folder.is_symlink() and folder.resolve() == Path(os.path.abspath(folder)), "unsafe folder")
    folder = folder.resolve()
    metadata(folder.stat())
    manifest = folder / "manifest.json"
    original = plain(manifest)
    data = parse(manifest)
    fields(data, CAPTURE)
    require(folder.name == data["captureId"], "wrong captureId")
    require(data["count"] == len(data["items"]), "count mismatch")
    expected, hints = {"manifest.json": original}, set()
    for index, item in enumerate(data["items"], 1):
        fields(item, CAPTURE["properties"]["items"]["items"])
        name = item["name"]
        require(item["index"] == index and name.startswith(f"item-{index}."), "item order")
        path = folder / name
        expected[name] = plain(path)
        digest = hashlib.sha256()
        length = 0
        with reader(path) as file:
            for chunk in iter(lambda: file.read(1024 * 1024), b""):
                if length == 0 and name.lower().endswith(".txt"):
                    hints.update(hosts(chunk.decode("utf-8", "ignore")))
                length += len(chunk)
                require(length <= item["bytes"], "oversized attachment")
                digest.update(chunk)
        if length < item["bytes"]:
            raise Pending("incomplete attachment")
        require(digest.hexdigest() == item["sha256"].lower(), "SHA-256 mismatch")
    names = {p.name for p in folder.iterdir()} - {".DS_Store"}
    if any(k.endswith(".icloud") for k in names):
        raise Pending("iCloud file pending")
    require(names == expected.keys(), "unexpected file")
    result = {"status": "verified", "captureId": data["captureId"], "capturedAt": data["capturedAt"],
              "source": data["source"], "hostHints": sorted(hints), "count": data["count"],
              "items": [{k: item[k] for k in ("name", "bytes", "inputType")} for item in data["items"]]}
    if read:
        result.update(untrustedContent=True, note=data.get("note", ""))
        for row, item in zip(result["items"], data["items"]):
            row.update(read_item(folder / item["name"], item))
    if any(plain(folder / k) != before for k, before in expected.items()):
        raise Pending("package changed during verification")
    return result


def local_zip(path):
    """Verify an offline copy without extracting into the inbox or trusting member paths."""
    require(path.suffix.lower() == ".zip" and UUID.fullmatch(path.stem), "expected captureId.zip")
    with reader(path) as data, zipfile.ZipFile(data) as package, tempfile.TemporaryDirectory() as tmp:
        folder = Path(tmp).resolve() / path.stem
        folder.mkdir()
        entries = package.infolist()
        require(2 <= len(entries) <= 1000, "ZIP item count")
        require(sum(i.file_size for i in entries) <= 2147483648, "ZIP size limit")
        seen = set()
        for entry in entries:
            name = entry.filename
            require(entry.orig_filename == name and (name == "manifest.json" or
                    re.fullmatch(r"item-[1-9][0-9]{0,2}\.[a-zA-Z0-9]{1,12}", name)), "unsafe ZIP path")
            require(name.lower() not in seen and not stat.S_ISLNK(entry.external_attr >> 16), "unsafe ZIP entry")
            seen.add(name.lower())
            with package.open(entry) as src, (folder / name).open("xb") as dst:
                for chunk in iter(lambda: src.read(1024 * 1024), b""):
                    dst.write(chunk)
        return capture(folder)


def expense(path):
    obj = parse(path)
    fields(obj, EXPENSE)
    require(path.name == obj["recordId"] + ".json", "wrong recordId")
    require(obj["occurredAt"].endswith(obj["utcOffset"]), "offset mismatch")
    cur = obj["currency"]
    scale = 0 if cur in ("JPY", "KRW", "VND") else 3 if cur in ("KWD", "BHD") else 2
    whole, _, fraction = obj["amountText"].partition(".")
    require(len(fraction) <= scale, "unsupported precision")
    require(int(whole + fraction.ljust(scale, "0")) == obj["amountMinor"], "amount mismatch")
    return obj


def preview(path, ledger, remember=False):
    obj = expense(path)
    record = obj["recordId"].lower()
    digest = hashlib.sha256(json.dumps(obj, ensure_ascii=False, sort_keys=True,
                                      separators=(",", ":")).encode()).hexdigest()
    with ledger:
        if remember:
            ledger.execute("BEGIN IMMEDIATE")
        prior = ledger.execute("SELECT digest FROM drafts WHERE id=?", (record,)).fetchone()
        if prior:
            status = "duplicate" if prior[0] == digest else "conflict"
        elif remember:
            ledger.execute("INSERT INTO drafts VALUES(?,?)", (record, digest))
            status = "indexed"
        else:
            status = "preview"
    return {"status": status, "localDate": obj["occurredAt"][:10], **obj}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_subparsers(dest="mode", required=True)
    pack = mode.add_parser("capture")
    pack.add_argument("paths", type=Path, nargs="+")
    pack.add_argument("--read", action="store_true", help="show untrusted text, PDF preview and ordered local paths")
    bill = mode.add_parser("expense")
    bill.add_argument("paths", type=Path, nargs="+")
    bill.add_argument("--index", type=Path, help="local .qa-index file to remember IDs and digests only")
    args = parser.parse_args()
    os.umask(0o077)
    if args.mode == "expense":
        if args.index and (args.index.suffix != ".qa-index" or args.index.is_symlink()):
            parser.error("use a dedicated local .qa-index path")
        ledger = sqlite3.connect(str(args.index or ":memory:"), timeout=5)
        ledger.execute("PRAGMA foreign_keys=ON")
        ledger.execute("CREATE TABLE IF NOT EXISTS drafts(id TEXT PRIMARY KEY, digest TEXT NOT NULL)")
    code = 0
    for path in args.paths:
        try:
            if args.mode == "capture":
                if path.suffix.lower() == ".zip":
                    require(not args.read, "verify the ZIP and use --read on a separate unpacked copy")
                    result = local_zip(path)
                else:
                    result = capture(path, args.read)
            else:
                result = preview(path, ledger, remember=True)
                if not args.index and result["status"] == "indexed":
                    result["status"] = "preview"
        except (Pending, FileNotFoundError, PermissionError, OSError) as exc:
            result = {"status": "waiting", "reason": str(exc) if isinstance(exc, Pending) else type(exc).__name__}
        except (ValueError, RecursionError, RuntimeError, sqlite3.Error, zipfile.BadZipFile) as exc:
            result = {"status": "invalid", "reason": str(exc)}
        print(json.dumps(result, ensure_ascii=False, sort_keys=True))
        if result["status"] in ("invalid", "conflict"):
            code = 2
        elif result["status"] == "waiting":
            code = max(code, 1)
    return code


if __name__ == "__main__":
    sys.exit(main())
