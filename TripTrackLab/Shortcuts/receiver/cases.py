"""Immutable materials shared by the acceptance client and receiver. No file input."""
import hashlib
import json

FIXED, OFF, LIVE = (f"af010000-0000-4000-8000-{i:012d}" for i in (6, 7, 8))
TEXTS = {
    FIXED: ("南京的青芦纸舟面馆，推荐桂花汤面，分店待核实。",
            "南京的微雨纸桥观景台，适合拍晨雾，具体机位待核实。"),
    OFF: ("南京的风铃纸巷，路线待核实。", "https://example.org/"),
    LIVE: ("南京的云帆纸月面馆，推荐青梅汤面，分店待核实。",),
}


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def encode(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True,
                      separators=(',', ':'), allow_nan=False).encode()


def files(key):
    items = []
    result = {}
    for i, text in enumerate(TEXTS[key], 1):
        name = f"item-{i}.txt"
        data = text.encode()
        result[name] = data
        items.append(dict(index=i, name=name, inputType="text", bytes=len(data), sha256=sha(data)))
    result["manifest.json"] = encode(dict(version=1, captureId=key, source="share", items=items,
            count=len(items), capturedAt="2026-12-28T01:00:00+08:00", note="南京虚构样例 · A+"))
    return result


def legacy_five(key):
    """Preserve the byte-for-byte v1 encoder for the already published 05."""
    items, result = [], {}
    for i in (1, 2):
        raw = f"TripTrack synthetic QA source {i}\n".encode()
        name = f"item-{i}.txt"
        result[name] = raw
        items.append(dict(name=name,index=i,inputType="text",bytes=len(raw),sha256=sha(raw)))
    doc = dict(version=1,captureId=key,source="share",capturedAt="2026-12-28T00:00:00+08:00",
               items=items,count=2)
    result["manifest.json"] = json.dumps(doc,sort_keys=True).encode()
    return result
