"""One-shot, credential-free QA probes. No arbitrary URLs, cookies, JS or tool calls."""
import argparse
from datetime import datetime, timezone
import hashlib
from html.parser import HTMLParser
import http.client
import ipaddress
import json
import signal
import socket
import ssl
import sys
from urllib.parse import urlsplit

STATIC = "https://example.org/"
SCRIPT = "https://quotes.toscrape.com/js/"
SYNTHETIC = "urn:triptrack:qa:script"
SAMPLE = "合成南京样例：青芦观景台，晨光机位待核实。"
# Only this local, immutable fixture may be passed into a separate offline browser.
HTML = f"""<!doctype html><html lang="zh"><head><meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
</head><body><main></main><script>
const p = document.createElement('p');
p.textContent = '{SAMPLE}';
document.querySelector('main').appendChild(p);
</script></body></html>"""
LIMIT = 192 * 1024
CHARS = 3000


class Rejected(Exception):
    pass


def decode(response):
    # No redirects, even to another permitted sample. Never follow a Location header.
    if 300 <= response.status < 400:
        raise Rejected("redirect")
    if response.status in (401, 403, 429):
        raise Rejected("restricted")
    if response.status != 200:
        raise Rejected("http-error")
    mime = response.getheader("Content-Type", "").split(";")[0].strip().lower()
    if mime != "text/html" or response.getheader("Content-Encoding", "identity") != "identity":
        raise Rejected("unsupported")
    body = response.read(LIMIT + 1)
    if len(body) > LIMIT:
        raise Rejected("oversize")
    declared = response.getheader("Content-Length")
    if declared is not None and str(len(body)) != declared:
        raise Rejected("incomplete")
    return body.decode("utf-8")


def fetch(source):
    if source not in (STATIC, SCRIPT):
        raise Rejected("not-allowed")
    url = urlsplit(source)
    host = url.hostname
    # IPv4 only. Resolve exactly once, reject mixed answers, pin the socket and SNI.
    answers = socket.getaddrinfo(host + ".", 443, socket.AF_INET, socket.SOCK_STREAM)
    if not answers:
        raise Rejected("dns")
    for family, _, _, _, address in answers:
        ip = ipaddress.ip_address(address[0])
        if (family != socket.AF_INET or address[1] != 443 or not ip.is_global
                or ip.is_multicast or ip.is_reserved or ip.version != 4):
            raise Rejected("unsafe-address")
    target = answers[0][4]
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as raw:
        raw.settimeout(5)
        raw.connect(target)
        if raw.getpeername() != target:
            raise Rejected("unsafe-address")
        with ssl.create_default_context().wrap_socket(raw, server_hostname=host) as tls:
            if tls.getpeername() != target:
                raise Rejected("unsafe-address")
            tls.sendall((f"GET {url.path} HTTP/1.1\r\nHost: {host}\r\nAccept: text/html\r\n"
                         "Accept-Encoding: identity\r\nConnection: close\r\n\r\n").encode("ascii"))
            with http.client.HTTPResponse(tls) as response:
                response.begin()
                return decode(response)


class Paragraphs(HTMLParser):
    """Restrict static extraction to visible-looking paragraphs on the two test pages."""
    void = set("area base br col embed hr img input link meta param source track wbr".split())
    skip = set("head script style svg template nav footer iframe noscript dialog".split())

    def __init__(self):
        super().__init__()
        self.stack = []
        self.script = False
        self.labels = []
        self.parts = []

    def handle_starttag(self, tag, attrs):
        fields = dict(attrs)
        if tag == "meta" and (fields.get("http-equiv") or "").lower() == "refresh":
            raise Rejected("redirect")
        if tag == "input" and (fields.get("type") or "").lower() == "password":
            raise Rejected("restricted")
        if tag == "script":
            self.script = True
        if tag in self.void:
            return
        if len(self.stack) >= 64:
            raise Rejected("unsupported")
        hidden = (tag in self.skip or "hidden" in fields or "style" in fields
                  or fields.get("aria-hidden") == "true")
        self.stack.append((tag, hidden))
        if tag == "p":
            self.parts.append("\n")

    def handle_endtag(self, tag):
        if self.stack and self.stack[-1][0] == tag:
            self.stack.pop()

    def handle_data(self, data):
        if any(hidden for _, hidden in self.stack):
            return
        self.labels.append(data)
        if any(tag == "p" for tag, _ in self.stack):
            self.parts.append(data.replace("\n", " "))

    def extract(self, html):
        self.feed(html)
        self.close()
        labels = "".join("".join(self.labels).lower().split())
        if any(s in labels for s in ("请登录", "登录后", "验证码", "在app内打开", "captcha",
                                     "verifyyouarehuman", "signintocontinue", "logintocontinue")):
            raise Rejected("restricted")
        paragraphs = [" ".join(line.split()) for line in "".join(self.parts).splitlines()]
        text = "\n".join(filter(None, paragraphs))
        if not text or (self.script and (len(text) < 8 or text.casefold() in {"login", "sign in"})):
            raise Rejected("needs-rendering" if self.script else "empty")
        return text


def report(source, text="", reason=""):
    truncated = len(text) > CHARS
    text = text[:CHARS]
    synthetic = source == SYNTHETIC
    if text:
        status = "readable" if synthetic else "partial"
        step = "" if synthetic else "仅提取网页段落，需全文时补充正文或截图"
    else:
        status = "link-only" if source in (STATIC, SCRIPT) else "unreadable"
        step = "请复制可见正文或保存截图" if not synthetic else "检查隔离浏览器是否完成脚本渲染"
    return dict(source=source, visitedAt=datetime.now(timezone.utc).isoformat(), status=status,
                reason=reason, nextStep=step, text=text, truncated=truncated,
                sha256=hashlib.sha256(text.encode()).hexdigest() if text else None,
                method="offline-dom" if synthetic else "https-static")


def inspect_dom(html):
    try:
        text = Paragraphs().extract(html)
        if text != SAMPLE:
            raise Rejected("unexpected-dom")
        return report(SYNTHETIC, text)
    except Rejected as error:
        return report(SYNTHETIC, reason=str(error))


def read(source):
    try:
        return report(source, Paragraphs().extract(fetch(source)))
    except Rejected as error:
        return report(source, reason=str(error))
    except (socket.timeout, TimeoutError):
        return report(source, reason="timeout")
    except (OSError, http.client.HTTPException, ValueError, AssertionError):
        return report(source, reason="transport-or-format")


def deadline(*_):
    raise TimeoutError()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["static", "script", "synthetic-html", "synthetic-check"])
    mode = parser.parse_args().mode
    if mode == "synthetic-html":
        sys.stdout.buffer.write(HTML.encode())
        return
    if mode == "synthetic-check":
        raw = sys.stdin.buffer.read(LIMIT + 1)
        result = (inspect_dom(raw.decode("utf-8", "replace")) if len(raw) <= LIMIT
                  else report(SYNTHETIC, reason="oversize"))
    else:
        signal.signal(signal.SIGALRM, deadline)
        signal.alarm(12)
        try:
            result = read(STATIC if mode == "static" else SCRIPT)
        finally:
            signal.alarm(0)
    print(json.dumps(result, sort_keys=True))
    if not result["text"]:
        sys.exit(2)


if __name__ == "__main__":
    main()
