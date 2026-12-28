"""Synthetic-only transfer tickets. SSH carries metadata, Mac talks to Box for the bytes."""
import json
import os
from pathlib import Path
import re
import sys
sys.path.insert(0, str(Path(__file__).resolve().parent))
import cases
import inbox
from store import Conflict, ROOT, Unavailable, endpoint

def issue(box, key, op, rel):
    if key not in cases.TEXTS:
        raise Conflict()
    folder = f"Incoming/{key}/"
    allowed = cases.files(key)
    if op == 'mkdir' and rel == folder[:-1]:
        box.mkdir(rel)
        return True
    if op == 'list' and rel == folder:
        names = box.names(folder)
        if names - allowed.keys():
            raise Conflict()
        return sorted(names)
    if op == 'download-link':
        if rel == f"Receipts/{key}.json" or rel in {folder+n for n in allowed}:
            pass
        elif key != cases.OFF and re.fullmatch(f"Candidates/{key}/[0-9a-f]{{64}}[.]json", rel):
            from candidate import result_path
            if rel != result_path(key):
                raise Conflict()
        else:
            raise Conflict()
    elif op == 'upload-link' and rel == folder:
        if 'manifest.json' in box.names(folder):
            raise Conflict()
    else:
        raise Conflict()
    box.check()
    url = box.api(op, ROOT+rel)
    endpoint(url)
    return url


def serve(key):
    if key not in cases.TEXTS or os.isatty(1):
        raise Conflict()
    box = inbox.credentials()
    if not box:
        raise Unavailable()
    for _ in range(150):
        line = sys.stdin.buffer.readline(512)
        if not line:
            return
        try:
            op, rel = json.loads(line)
            value = issue(box, key, op, rel)
            reply = {'ok': value}
        except FileNotFoundError:
            reply = {'error':'missing'}
        except Conflict:
            reply = {'error':'conflict'}
        except Exception:
            reply = {'error':'transport'}
        sys.stdout.buffer.write(cases.encode(reply) + b'\n')
        sys.stdout.buffer.flush()


if __name__ == '__main__':
    try:
        serve(sys.argv[1])
    except Exception:
        sys.exit(1)
