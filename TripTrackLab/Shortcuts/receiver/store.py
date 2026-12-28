"""Restricted Seafile repository client. No redirects, cookies or URL logging."""
import http.client
import json
import re
import uuid
from urllib.parse import urlencode, urlsplit

HOST = "box.nju.edu.cn"
ROOT = "/test/shortcut-inbox-a/"
LIMIT = 64 * 1024 * 1024


class Unavailable(Exception):
    pass


class Conflict(Exception):
    pass


def endpoint(url):
    parsed = urlsplit(url)
    if (parsed.scheme != "https" or parsed.netloc not in (HOST, HOST + ":443")
            or parsed.fragment or not parsed.path.startswith("/seafhttp/")
            or ".." in parsed.path or "\\" in parsed.path):
        raise Conflict("untrusted transfer host")
    return parsed.path + ("?" + parsed.query if parsed.query else "")


class Box:
    def __init__(self, token):
        if not re.fullmatch(r"[!-~]{8,512}", token):
            raise Unavailable("credential")
        self.token = token
        self.verified = False

    def request(self, url, body=None, mime=None, auth=False, limit=2*1024*1024):
        headers = {"Content-Type": mime} if mime else {}
        if auth:
            headers["Authorization"] = "Token " + self.token
        con = http.client.HTTPSConnection(HOST, timeout=35)
        try:
            con.request("GET" if body is None else "POST", url, body=body, headers=headers)
            response = con.getresponse()
            if response.status == 404:
                raise FileNotFoundError()
            if not 200 <= response.status < 300:
                raise Unavailable("http-" + str(response.status))
            data = response.read(limit + 1)
            if len(data) > limit:
                raise Conflict("oversize")
            return data
        except (http.client.HTTPException, TimeoutError) as error:
            raise Unavailable("transport") from error
        finally:
            con.close()

    def api(self, op, path, create=False):
        if not (path == "/test/" or path == ROOT.rstrip("/") or path.startswith(ROOT)) or ".." in path:
            raise Conflict("scope")
        url = "/api/v2.1/via-repo-token/" + op + "/?" + urlencode({"path":path})
        raw = self.request(url, b"operation=mkdir" if create else None,
                           "application/x-www-form-urlencoded" if create else None, auth=True)
        if create:
            return
        try:
            return json.loads(raw)
        except ValueError:
            raise Unavailable("unexpected-response") from None

    def listing(self, path):
        obj = self.api("dir", path)
        if not isinstance(obj,dict) or obj.get("repo_name") != "triptrack" or not isinstance(obj.get("dirent_list"),list):
            raise Conflict("library")
        names = [item.get("name") or item.get("obj_name") for item in obj["dirent_list"] if isinstance(item,dict)]
        if len(names) != len(obj["dirent_list"]) or not all(isinstance(n,str) for n in names):
            raise Conflict("listing")
        self.verified = True
        return set(names)

    def check(self):
        if not self.verified:
            self.listing(ROOT)

    def setup(self):
        for parent, child in [("/test/","shortcut-inbox-a"), (ROOT,"Incoming"), (ROOT,"Receipts")]:
            if child not in self.listing(parent):
                self.api("dir",parent+child,True)
        self.listing(ROOT+"Incoming/")
        self.listing(ROOT+"Receipts/")

    def names(self, rel):
        return self.listing(ROOT+rel)

    def get(self, rel, limit=LIMIT):
        self.check()
        url = self.api("download-link", ROOT+rel)
        if not isinstance(url,str):
            raise Unavailable("link")
        return self.request(endpoint(url),limit=limit)

    def put(self, rel, data):
        directory, name = rel.rsplit("/",1)
        if not re.fullmatch(r"[a-zA-Z0-9_.-]{1,90}", name) or ".." in name:
            raise Conflict("name")
        parent=ROOT+directory+"/"
        if name in self.listing(parent):
            if self.get(rel) != data:
                raise Conflict("existing")
            return
        path=endpoint(self.api("upload-link",parent))
        path+=("&" if "?" in path else "?")+"ret-json=1"
        boundary=uuid.uuid4().hex
        prefix=(f'--{boundary}\r\nContent-Disposition: form-data; name="parent_dir"\r\n\r\n{parent}\r\n'
                f'--{boundary}\r\nContent-Disposition: form-data; name="replace"\r\n\r\n0\r\n'
                f'--{boundary}\r\nContent-Disposition: form-data; name="file"; filename="{name}"\r\n'
                'Content-Type: application/octet-stream\r\n\r\n').encode()
        response=self.request(path,prefix+data+f'\r\n--{boundary}--\r\n'.encode(),
                              "multipart/form-data; boundary="+boundary)
        if [v.get("name") for v in json.loads(response)] != [name] or self.get(rel) != data:
            raise Conflict("readback")

    def mkdir(self, rel):
        parent, name = rel.rsplit("/",1)
        if name not in self.listing(ROOT+parent+"/"):
            self.api("dir",ROOT+rel,True)
