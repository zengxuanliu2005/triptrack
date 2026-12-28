"""Single acceptance ledger. Provision once, never reset on startup or date change."""
from contextlib import contextmanager
from pathlib import Path
import sqlite3

LEDGER = Path('/var/lib/tt-analysis/night.sqlite')
LIMIT = 10


def provision(path):
    # An existing, empty or damaged ledger must never be reinitialized.
    with path.open('xb'):
        pass
    with database(path) as db:
        db.executescript("""
            BEGIN IMMEDIATE;
            CREATE TABLE gate (id INTEGER PRIMARY KEY CHECK(id=1), used INTEGER NOT NULL
                CHECK(used BETWEEN 0 AND 10), enabled INTEGER NOT NULL CHECK(enabled IN (0,1)));
            INSERT INTO gate VALUES (1,0,0);
            CREATE TABLE attempts (n INTEGER PRIMARY KEY CHECK(n BETWEEN 1 AND 10),
                package TEXT NOT NULL, task TEXT NOT NULL UNIQUE, status TEXT NOT NULL,
                elapsed_ms INTEGER, input_tokens INTEGER, output_tokens INTEGER);
            COMMIT;
        """)


@contextmanager
def database(path):
    db = sqlite3.connect(path.as_uri() + '?mode=rw', uri=True, timeout=5)
    try:
        db.execute('PRAGMA synchronous=FULL')
        db.execute('PRAGMA foreign_keys=ON')
        with db:
            yield db
    finally:
        db.close()


def status(db):
    used, enabled = db.execute('SELECT used,enabled FROM gate WHERE id=1').fetchone()
    count, last = db.execute('SELECT count(*),coalesce(max(n),0) FROM attempts').fetchone()
    if not (0 <= used == count == last <= LIMIT and enabled in (0, 1)):
        raise ValueError('ledger inconsistent')
    return used, enabled


def reserve(path, package, task):
    with database(path) as db:
        db.execute('BEGIN IMMEDIATE')
        used, enabled = status(db)
        if not enabled or used >= LIMIT:
            raise PermissionError('disabled or exhausted')
        if db.execute("SELECT 1 FROM attempts WHERE task=? OR status IN ('unknown','timeout')",
                      (task,)).fetchone():
            raise PermissionError('duplicate or uncertain')
        if db.execute('SELECT count(*) FROM attempts WHERE package=?', (package,)).fetchone()[0] >= 2:
            raise PermissionError('package limit')
        db.execute('INSERT INTO attempts(n,package,task,status) VALUES (?,?,?,?)',
                   (used+1, package, task, 'unknown'))
        db.execute('UPDATE gate SET used=used+1,enabled=0 WHERE id=1')
        return used+1


def finish(path, number, result, elapsed, usage):
    with database(path) as db:
        changed = db.execute("""UPDATE attempts SET status=?,elapsed_ms=?,input_tokens=?,output_tokens=?
            WHERE n=? AND status='unknown'""", (result, elapsed, usage.get('prompt_tokens'),
                                                 usage.get('completion_tokens'), number))
        if changed.rowcount != 1:
            raise ValueError('lost reservation')
