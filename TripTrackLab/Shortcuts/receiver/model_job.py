"""One-shot ECS acceptance worker. No Box access, arbitrary input, tools or automatic retry."""
import http.client
import os
from pathlib import Path
import sys
import time

sys.path[:0] = [str(Path(__file__).resolve().parent),str(Path(__file__).resolve().parents[1])]
import budget
import candidate
import cases
import check

KEY = cases.LIVE
TASK = candidate.identity(KEY)['resultId']
CACHE = budget.LEDGER.parent/(TASK+'.json')


def request_body():
    messages = [dict(role="system",content=candidate.PROMPT),
                dict(role="user",content=cases.encode(candidate.segments(KEY)).decode())]
    body = cases.encode(dict(model='deepseek-flash', messages=messages, thinking={'type':'disabled'},
                             stream=False, response_format={'type':'json_object'},max_tokens=1000))
    check.require(len(body.decode())<=2000,'input limit')
    return body


def decode(raw, usage):
    response = candidate.parse(raw)
    usage.update(candidate.tokens(response['usage']))
    choice, = response['choices']
    if choice['finish_reason'] == 'length':
        return 'truncated', None
    message = choice['message']
    if (choice['finish_reason'] != 'stop' or message.get('tool_calls') or
            message.get('function_call') or message.get('role') != 'assistant'):
        return 'rejected', None
    content = message['content']
    if not isinstance(content, str) or not content.strip():
        return 'empty', None
    data = candidate.parse(content)
    try:
        return 'ok', candidate.make(KEY, data, usage, response['model'])
    except ValueError:
        return 'evidence-or-schema', None


def once(approval, secret, ledger, cache, connection):
    check.require(approval==TASK and not cache.exists(), 'no admission')
    check.require(8<=len(secret)<=512 and all(33<=ord(c)<=126 for c in secret),'credential')
    body = request_body()
    n = budget.reserve(ledger,KEY,TASK)
    start = time.monotonic()
    status, usage, result = 'unknown', {}, None
    try:
        connection.request('POST','/chat/completions',body,
                           {'Content-Type':'application/json','Authorization':'Bearer '+secret})
        response = connection.getresponse()
        code = response.status
        if code != 200:
            status = {400:'parameter',401:'auth',402:'balance',403:'denied',422:'parameter',
                      429:'rate-limit'}.get(code, 'server' if code>=500 else 'http-rejected')
        else:
            raw = response.read(65537)
            if len(raw)>65536:
                status = 'oversize'
            else:
                status, result = decode(raw, usage)
    except TimeoutError:
        status = 'timeout'
    except (http.client.HTTPException,OSError):
        status = 'unknown'
    except (ValueError,KeyError,TypeError,RecursionError,AttributeError):
        status = 'format'
    finally:
        connection.close()
    if result is not None:
        # The normalized artifact is the sole retry input if the Box write fails.
        # No raw requests, vendor responses, credential or exception messages on disk.
        with cache.open('xb') as out:
            out.write(cases.encode(result))
            out.flush()
            os.fsync(out.fileno())
    elapsed = int((time.monotonic()-start)*1000)
    budget.finish(ledger,n,status,elapsed,usage)
    return dict(attempt=n,status=status,elapsed_ms=elapsed,usage=usage)


def cached(path):
    # DynamicUser may link the systemd-managed state directory into /var/lib/private.
    # Resolve only that trusted parent. The file itself must remain a regular file.
    root = path.parent.resolve(strict=True)
    if path == CACHE and root not in (CACHE.parent, Path("/var/lib/private/tt-analysis")):
        raise ValueError("unexpected state directory")
    return candidate.validate(KEY, check.parse(root/path.name))


def main():
    os.umask(0o077)
    mode, = sys.argv[1:]
    if mode == 'run':
        approval = sys.stdin.buffer.read(66)
        if approval != (TASK+'\n').encode():
            raise PermissionError()
        path = Path(os.environ['CREDENTIALS_DIRECTORY'])/'deepseek'
        if not path.is_file() or path.stat().st_size>514:
            raise PermissionError()
        report = once(TASK,path.read_text('ascii').strip(),budget.LEDGER,CACHE,
                      http.client.HTTPSConnection('api.deepseek.com',443,timeout=40))
        print(cases.encode(report).decode())
        if report['status']!='ok':
            sys.exit(2)
        return
    with budget.database(budget.LEDGER) as db:
        used, enabled = budget.status(db)
        if mode == 'status':
            print('used',used,'enabled',enabled)
            for row in db.execute('SELECT n,status,elapsed_ms,input_tokens,output_tokens FROM attempts ORDER BY n'):
                print(*row)
        elif mode == 'export':
            if enabled or not db.execute("SELECT 1 FROM attempts WHERE task=? AND status='ok'",(TASK,)).fetchone():
                raise PermissionError()
            verified = cached(CACHE)
            sys.stdout.buffer.write(cases.encode(verified))
        else:
            raise ValueError()


if __name__=='__main__':
    try:
        main()
    except Exception as exc:
        print('model stopped',type(exc).__name__,file=sys.stderr)
        sys.exit(1)
