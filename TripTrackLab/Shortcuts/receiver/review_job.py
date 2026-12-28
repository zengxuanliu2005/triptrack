"""Box-only one-shot jobs. No API key or model calls. Each result has one stable path."""
from pathlib import Path
import sys
import tempfile
sys.path.insert(0,str(Path(__file__).resolve().parent))
import inbox
import cases
import candidate
from store import Conflict


def verify(box, key):
    with tempfile.TemporaryDirectory() as tmp:
        result = inbox.receipt(box,key,Path(tmp).resolve())
        if box.get('Receipts/'+key+'.json',8192) != cases.encode(result):
            raise Conflict('receipt')
    return candidate.identity(key)['resultId']


def write(box, key, data):
    candidate.validate(key, data)
    encoded = cases.encode(data)
    path = candidate.result_path(key)
    if 'Candidates' not in box.names(''):
        from store import ROOT
        box.api('dir', ROOT+'Candidates', True)
    box.mkdir('Candidates/'+key)
    if box.names('Candidates/'+key+'/') - {path.split('/')[-1]}:
        raise Conflict('unexpected results')
    box.put(path, encoded)
    if box.get(path,65536) != encoded:
        raise Conflict('result changed')
    return data['resultId']


def perform(box, action):
    if action == 'fixture':
        verify(box,cases.FIXED)
        return write(box, cases.FIXED, candidate.make(cases.FIXED, candidate.fixture()))
    task = verify(box,cases.LIVE)
    if action == 'prepare':
        if 'Candidates' in box.names('') and cases.LIVE in box.names('Candidates/'):
            if box.names('Candidates/'+cases.LIVE+'/'):
                raise Conflict('already processed')
        return task
    if action == 'publish':
        raw = sys.stdin.buffer.read(65537)
        if len(raw) > 65536:
            raise Conflict('oversize')
        return write(box, cases.LIVE, candidate.parse(raw))
    raise ValueError()


if __name__ == '__main__':
    try:
        print(perform(inbox.credentials(),sys.argv[1]))
    except Exception as exc:
        print('review stopped',type(exc).__name__,file=sys.stderr)
        sys.exit(1)
