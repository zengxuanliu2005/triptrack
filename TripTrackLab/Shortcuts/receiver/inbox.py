"""Stage A receiver. The SSH path enqueues only. The worker never invokes a model or a shell."""
import argparse
import contextlib
import hashlib
import json
import os
from pathlib import Path
import socket
import sqlite3
import sys
import tempfile
import threading
import time

HERE=Path(__file__).resolve().parent
sys.path[:0]=[str(HERE),str(HERE.parent)]
import check
import cases
from store import Box, Conflict, LIMIT, Unavailable
from wake import KEY, parse, send

DB=Path("/var/lib/tt-inbox/queue.sqlite")
# Only these controlled fixtures are eligible for live processing during acceptance.
CASES=tuple(f"af010000-0000-4000-8000-{n:012d}" for n in range(1,6)) + tuple(cases.TEXTS)
DELAYS=(60,300,1800,7200,43200,86400)


@contextlib.contextmanager
def database(path=DB):
    conn=sqlite3.connect(path,timeout=4)
    try:
        conn.execute("PRAGMA foreign_keys=ON")
        conn.execute("PRAGMA busy_timeout=4000")
        conn.execute("PRAGMA journal_mode=WAL")
        conn.execute("""CREATE TABLE IF NOT EXISTS jobs(
              id TEXT PRIMARY KEY, state TEXT NOT NULL, due INTEGER NOT NULL, attempts INTEGER DEFAULT 0,
              fingerprint TEXT, origin TEXT NOT NULL, reason TEXT, received INTEGER NOT NULL, completed INTEGER)""")
        conn.row_factory=sqlite3.Row
        with conn:
            yield conn
    finally:
        conn.close()


def enqueue(conn,key,origin="ssh",allowlist=CASES):
    if not KEY.fullmatch(key) or key not in allowlist:
        raise ValueError("not an approved fixture")
    now=int(time.time())
    with conn:
        added=conn.execute("INSERT OR IGNORE INTO jobs(id,state,due,origin,received) VALUES(?,?,?,?,?)",
                           (key,"queued",now,origin,now)).rowcount
        if added:
            return "queued"
        state=conn.execute("SELECT state FROM jobs WHERE id=?",(key,)).fetchone()[0]
        if state=="verified":
            return "verified"
        if state in ("blocked","invalid","conflict"):
            return "blocked"
        return "duplicate"


def weekly(conn,box,allowlist=CASES):
    count=0
    for key in sorted(box.names("Incoming/")):
        if KEY.fullmatch(key) and key in allowlist:
            if enqueue(conn,key,"weekly",allowlist)=="queued":
                count+=1
            else:
                # Give exhausted network/partial jobs one new check per weekly pass.
                # Do not reset the retry budget or reopen conflicts and invalid data.
                with conn:
                    count+=conn.execute(
                        "UPDATE jobs SET state='queued',due=?,origin='weekly' WHERE id=? AND state='blocked'",
                        (int(time.time()),key)).rowcount
    return count


def receipt(box,key,root):
    prefix=f"Incoming/{key}/"
    raw=box.get(prefix+"manifest.json",check.MAX_JSON)
    if not raw:
        raise check.Pending("empty manifest")
    if key in cases.TEXTS and raw != cases.files(key)["manifest.json"]:
        raise Conflict("not the approved synthetic manifest")
    folder=root/key
    folder.mkdir()
    path=folder/"manifest.json"
    path.write_bytes(raw)
    doc=check.parse(path)
    check.fields(doc,check.CAPTURE)
    check.require(doc["captureId"]==key and doc["count"]==len(doc["items"]),"count or id")
    expected={"manifest.json"}
    total=0
    for index,item in enumerate(doc["items"],1):
        check.fields(item,check.CAPTURE["properties"]["items"]["items"])
        check.require(item["index"]==index and item["name"].startswith(f"item-{index}."),"index")
        expected.add(item["name"])
        total+=item["bytes"]
        check.require(item["bytes"]<=LIMIT and total<=256*1024*1024,"qa size limit")
    names=box.names(prefix)
    if expected-names:
        raise check.Pending("missing files")
    if names-expected:
        raise Conflict("additional files")
    for item in doc["items"]:
        (folder/item["name"]).write_bytes(box.get(prefix+item["name"],item["bytes"]))
    check.capture(folder)
    if box.get(prefix+"manifest.json",check.MAX_JSON)!=raw or box.names(prefix)!=names:
        raise check.Pending("changed while reading")
    return {"version":1,"captureId":key,"manifestSHA256":hashlib.sha256(raw).hexdigest(),
            "items":doc["count"],"bytes":total,"status":"verified","analysis":"not_requested"}


def run_one(conn,box,now=None):
    """Single consumer. Crash before commit leaves the job due, and remote receipt is idempotent."""
    now=int(time.time()) if now is None else now
    job=conn.execute("SELECT * FROM jobs WHERE state IN ('queued','retry') AND due<=? ORDER BY due,id LIMIT 1",
                     (now,)).fetchone()
    if not job:
        return False
    key=job["id"]
    try:
        if key not in CASES:
            raise Conflict("outside QA")
        with tempfile.TemporaryDirectory() as tmp:
            result=receipt(box,key,Path(tmp).resolve())
        encoded=json.dumps(result,sort_keys=True,separators=(",",":")).encode()
        box.put("Receipts/"+key+".json",encoded)
        with conn:
            conn.execute("UPDATE jobs SET state='verified',fingerprint=?,completed=?,reason=NULL WHERE id=?",
                         (result["manifestSHA256"],int(time.time()),key))
        return True
    except Conflict:
        state,reason="conflict","conflict"
    except (check.Pending,FileNotFoundError):
        state,reason="retry","incomplete"
    except (OSError,Unavailable):
        state,reason="retry","transport"
    except (ValueError,KeyError,TypeError,RecursionError):
        state,reason="invalid","invalid"
    tries=job["attempts"]
    if state=="retry" and tries>=len(DELAYS):
        state="blocked"
    due=now+DELAYS[min(tries,len(DELAYS)-1)]
    with conn:
        conn.execute("UPDATE jobs SET state=?,due=?,attempts=attempts+1,reason=? WHERE id=?",
                     (state,due,reason,key))
    return True


def credentials():
    base=os.environ.get("CREDENTIALS_DIRECTORY")
    if not base:
        return None
    file=Path(base)/"repo"
    return Box(file.read_text().strip()) if file.is_file() else None


def worker(signal):
    box=credentials()
    if box is None:
        print("QA credential pending; inbox notifications only",flush=True)
        return
    with database() as conn:
        while True:
            signal.clear()
            if run_one(conn,box):
                continue
            due=conn.execute("SELECT min(due) FROM jobs WHERE state IN ('queued','retry')").fetchone()[0]
            # Local queue only. Weekly insertions are also picked up after a service restart.
            signal.wait(600 if due is None else max(1,min(600,due-time.time())))


def serve():
    if int(os.getenv("LISTEN_PID","0"))!=os.getpid() or os.getenv("LISTEN_FDS")!="1":
        raise RuntimeError("systemd socket required")
    listener=socket.socket(fileno=3)
    event=threading.Event()
    pending=threading.Thread(target=worker,args=(event,),daemon=True)
    with database() as conn:
        pending.start()
        listener.settimeout(20)
        while True:
            if not pending.is_alive() and credentials() is not None:
                raise RuntimeError("worker stopped")
            try:
                client,_=listener.accept()
            except socket.timeout:
                continue
            with client:
                client.settimeout(1)
                try:
                    line=client.recv(65,socket.MSG_WAITALL).decode("ascii")
                    reply=enqueue(conn,parse(line))
                    event.set()
                except (ValueError,OSError,sqlite3.Error):
                    reply="rejected"
                with contextlib.suppress(OSError):
                    client.sendall((reply+"\n").encode("ascii"))


def main():
    os.umask(0o077)
    parser=argparse.ArgumentParser()
    parser.add_argument("mode",choices=["serve","weekly","status","setup"])
    mode=parser.parse_args().mode
    if mode=="serve":
        serve()
        return
    with database() as conn:
        if mode=="status":
            for row in conn.execute("SELECT id,state,attempts,origin,reason,completed FROM jobs ORDER BY id"):
                print(dict(row))
            return
        box=credentials()
        if box is None:
            print("credential pending; no Box access")
            return
        if mode=="setup":
            box.setup()
            print("QA paths ready")
        else:
            added=weekly(conn,box)
            print("weekly new",added)
            if added:
                row=conn.execute("SELECT id FROM jobs WHERE state='queued' AND origin='weekly' LIMIT 1").fetchone()
                if row:
                    send("tt1 "+row["id"])


if __name__=="__main__":
    try:
        main()
    except Exception as exc:
        print("receiver failed:",type(exc).__name__)
        sys.exit(1)
