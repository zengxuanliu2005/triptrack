"""Offline integration tests. No real installation, keys, service or network."""
import base64
import ctypes
import fcntl
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

import package
import update as u


def apple_swap(other):
    result = ctypes.CDLL(None, use_errno=True).renamex_np(os.fsencode(u.ROOT), os.fsencode(other), 2)
    if result:
        raise OSError(ctypes.get_errno(), "renamex_np")


def make_asset(data, version="0.8.2", build=16):
    return dict(name=f"TripTrack-Server-{version}-{build}.zip", size=len(data), sha256=u.sha(data))


class UpdateTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.raw = package.build()
        cls.files = u.unpack(cls.raw, make_asset(cls.raw))

    def setUp(self):
        self.addCleanup(os.umask, os.umask(0o077))
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.base = Path(folder.name).resolve()
        settings = dict(ROOT=self.base / "install", STATE=self.base / "state", KEY=self.base / "key",
                        OPENSSL=shutil.which("openssl"), idle=lambda: None, health=self.restarts)
        if sys.platform == "darwin":
            settings["exchange"] = apple_swap
        patches = patch.multiple(u, **settings)
        patches.start()
        self.addCleanup(patches.stop)
        u.STATE.mkdir(mode=0o700)
        (u.ROOT / "receiver").mkdir(parents=True)
        for name, data in self.files.items():
            (u.ROOT / name).write_bytes(data)
        (u.ROOT / "receiver/inbox.py").write_bytes(b"# original\n")
        for name in u.LOCAL:
            local = u.ROOT / name
            local.write_bytes(b"# local\n")
            local.chmod(0o700)
        self.original = u.snapshot(u.ROOT)
        self.actions = []
        self.fail_restart = False

    def restarts(self, restart):
        self.actions.append(restart)
        if self.fail_restart and restart:
            self.fail_restart = False
            raise OSError("test")

    def signed(self, build=16, version="0.8.2", data=None, name=None):
        if data is None:
            data = self.raw
        fields = dict(format=1, product="TripTrack", version=version, build=build,
                      tag=f"v{version}-build.{build}", assets={"server": make_asset(data, version, build)})
        if name:
            fields["assets"]["server"]["name"] = name
        raw = json.dumps(fields).encode()
        (self.base / "raw").write_bytes(raw)

        def openssl(*args):
            return subprocess.check_output([u.OPENSSL, *args], cwd=self.base)

        if not u.KEY.exists():
            openssl("genpkey", "-algorithm", "Ed25519", "-out", "throwaway")
            public = openssl("pkey", "-in", "throwaway", "-pubout", "-outform", "DER")
            u.KEY.write_bytes(base64.b64encode(public[-32:]) + b"\n")
        sig = openssl("pkeyutl", "-sign", "-rawin", "-inkey", "throwaway", "-in", "raw")
        prefix = u.RELEASES + f"download/{fields['tag']}/TripTrack-update."
        self.manifest = prefix + "json"
        self.asset = u.RELEASES + f"download/{fields['tag']}/{fields['assets']['server']['name']}"
        self.downloads = {self.manifest: raw, prefix + "sig": base64.b64encode(sig) + b"\n",
                          self.asset: data}
        self.api = "https://api.github.com/repos/zengxuanliu2005/triptrack/releases/"
        self.metadata = self.api + "latest"
        self.downloads[self.metadata] = json.dumps(dict(
            tag_name=fields["tag"], draft=False, prerelease=False,
            assets=[dict(id=n, name=url.rsplit("/", 1)[-1], state="uploaded")
                    for n, url in enumerate(self.downloads, 100)])).encode()

    def test_official_asset_api_on_versioned_timeout(self):
        self.signed()
        requests = []
        def fetch(url, limit):
            requests.append(url)
            self.assertNotIn("latest/download/", url)
            if url == self.metadata:
                return self.downloads[url]
            if url.startswith(u.RELEASES):
                raise TimeoutError()
            return list(self.downloads.values())[int(url.rsplit("/",1)[1]) - 100]
        with patch.object(u, "download", side_effect=fetch):
            self.assertIn("16", u.locked("update"))
        self.assertEqual(requests[::2][1:], [self.api + "assets/" + str(i) for i in (100,101,102)])
        self.assertEqual(self.actions, [False,True])

    def test_metadata_outage_falls_back_to_verified_legacy_entry(self):
        self.signed()
        def fetch(url, limit):
            if url == self.metadata:
                raise TimeoutError()
            return self.downloads[url.replace("latest/download/", "download/v0.8.2-build.16/")]
        with patch.object(u, "download", side_effect=fetch):
            self.assertIn("16", u.locked("update"))

    def test_bad_metadata_cannot_choose_another_host_or_build(self):
        for overrides in ({"tag_name":"v0.8.2-build.17"}, {"draft":True}, {"prerelease":True},
                          {"tag_name":"../invalid"}, {"assets":[]}):
            self.signed()
            data = json.loads(self.downloads[self.metadata])
            data.update(overrides)
            self.downloads[self.metadata] = json.dumps(data).encode()
            # A different tag may serve the old, correctly signed files.
            for url, blob in list(self.downloads.items()):
                if url.startswith(u.RELEASES):
                    self.downloads[url.replace("v0.8.2-build.16", data["tag_name"])] = blob
            with self.assertRaises(u.Refused):
                self.run_cli("update")
        self.assertFalse(self.actions)

    def run_cli(self, action):
        with patch.object(u, "download", side_effect=lambda url, _: self.downloads[url]):
            return u.locked(action)

    def test_concurrent_updater_refused(self):
        fd = os.open(u.STATE, os.O_RDONLY | os.O_DIRECTORY)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            with self.assertRaisesRegex(u.Refused, "正在运行"):
                self.run_cli("update")
        finally:
            os.close(fd)

    def test_signed_invalid_release(self):
        for kwargs in ({"build": 15}, {"version": "0.8.1"}, {"name": "../file.zip"}):
            self.signed(**kwargs)
            self.downloads.pop(self.asset)
            with self.assertRaises(u.Refused):
                self.run_cli("update")
        self.assertFalse(self.actions)

    def test_receiver_socket_probe_without_jobs(self):
        # An unnamed socket pair exercises the packaged parser and a temporary SQLite queue.
        program = """
import os, socket, sys
from pathlib import Path
from unittest.mock import Mock, patch
sys.path.insert(0, str(Path("receiver").resolve()))
import inbox
assert inbox.credentials() is None
database = inbox.database
inbox.database = lambda: database(Path("isolated.sqlite"))
os.environ.update(LISTEN_PID=str(os.getpid()), LISTEN_FDS="1")
client, server = socket.socketpair()
with client, server:
    client.settimeout(5)
    client.sendall(b"?")
    client.shutdown(socket.SHUT_WR)
    listener = Mock()
    listener.accept.side_effect = [(server, None), StopIteration()]
    with patch.object(inbox.socket, "socket", return_value=listener):
        try:
            inbox.serve()
        except StopIteration:
            pass
    assert client.recv(9, socket.MSG_WAITALL) == b"rejected\\n"
with inbox.database() as conn:
    assert conn.execute("SELECT count(*) FROM jobs").fetchone()[0] == 0
"""
        (u.ROOT / "receiver/inbox.py").write_bytes(self.files["receiver/inbox.py"])
        subprocess.run([sys.executable, "-IB", "-c", program], cwd=u.ROOT, env={}, check=True,
                       stdout=subprocess.DEVNULL, timeout=10)

    def test_reproducible_public_tree_and_old_receipts(self):
        source = self.base / "public"
        (source / "receiver").mkdir(parents=True)
        for name, data in self.files.items():
            (source / name).write_bytes(data)
        (source / "receiver/ignored.txt").write_text("unused")
        self.assertEqual(package.build(source), self.raw)
        self.assertNotIn(b"/usr/bin/ssh", self.raw)
        self.assertNotIn(b"TicketBox", self.raw)
        subprocess.run([sys.executable, "-IB", "-c", """
from pathlib import Path
import sys, tempfile
sys.path.insert(0, str(Path('receiver').resolve()))
import tickets, inbox, cases, review_job, model_job, public_text
assert len(inbox.CASES) == 8
class Box:
    def get(self, name, limit):
        return files[name.split('/')[-1]]
    def names(self, prefix):
        return set(files)
for key in inbox.CASES[4:]:
    files = cases.files(key) if key in cases.TEXTS else cases.legacy_five(key)
    with tempfile.TemporaryDirectory() as tmp:
        result = inbox.receipt(Box(), key, Path(tmp).resolve())
        assert result['status'] == 'verified' and result['captureId'] == key
"""], cwd=source, env={}, check=True)
        (source / "check.py").write_bytes(b"unreviewed")
        with self.assertRaises(ValueError):
            package.build(source)

    def test_check_update_noop_rollback_and_reinstall(self):
        self.signed()
        raw = self.downloads.pop(self.asset)
        self.assertIn("16", self.run_cli("check"))
        self.assertFalse(self.actions)
        self.assertEqual(self.original, u.snapshot(u.ROOT))
        self.downloads[self.asset] = raw
        self.run_cli("update")
        self.assertEqual(self.actions, [False, True])
        self.assertEqual((u.ROOT / "receiver/inbox.py").read_bytes(), self.files["receiver/inbox.py"])
        for name in u.LOCAL:
            self.assertEqual((u.ROOT / name).read_bytes(), b"# local\n")
            self.assertEqual((u.ROOT / name).stat().st_mode & 0o777, 0o700)
        del self.downloads[self.asset]
        self.assertIn("最新", self.run_cli("update"))
        self.assertEqual(self.actions, [False, True, False])
        self.downloads.clear()
        self.run_cli("rollback")
        self.assertEqual(self.original, u.snapshot(u.ROOT))
        with self.assertRaises(u.Refused):
            self.run_cli("rollback")
        self.signed()
        self.run_cli("update")

    def test_replays_and_replacements_after_rollback(self):
        self.signed()
        self.run_cli("update")
        self.signed(build=17, version="0.8.3")
        self.run_cli("update")
        self.run_cli("rollback")
        for kwargs in ({}, {"build": 18}, {"build": 17, "version": "0.8.3", "data": b"different"}):
            self.signed(**kwargs)
            with self.assertRaisesRegex(u.Refused, "降级"):
                self.run_cli("update")

    def test_bad_signature_and_damaged_asset(self):
        self.signed()
        self.downloads[self.manifest] += b" "
        with self.assertRaisesRegex(u.Refused, "签名"):
            self.run_cli("update")
        self.signed()
        self.downloads[self.asset] = self.raw[:-1] + b"!"
        with self.assertRaisesRegex(u.Refused, "摘要"):
            self.run_cli("update")
        self.assertFalse(self.actions)
        self.assertEqual(self.original, u.snapshot(u.ROOT))

    def test_malicious_archives(self):
        for unsafe in ("../outside", "/outside", "symlink", "extra"):
            out = io.BytesIO()
            with zipfile.ZipFile(out, "w") as z:
                for name, data in self.files.items():
                    entry = zipfile.ZipInfo(name)
                    entry.external_attr = 0o100644 << 16
                    if name == "check.py":
                        if unsafe == "symlink":
                            entry.external_attr = 0o120777 << 16
                        else:
                            entry.filename = unsafe
                    z.writestr(entry, data)
            raw = out.getvalue()
            with self.assertRaises(u.Refused):
                u.unpack(raw, make_asset(raw))

    def test_local_symlink_and_damaged_backup(self):
        self.signed()
        self.run_cli("update")
        backup = next(u.STATE.glob("slot-*")) / "check.py"
        backup.write_bytes(b"changed")
        with self.assertRaises(u.Refused):
            self.run_cli("rollback")
        backup.unlink()
        backup.symlink_to(u.ROOT / "check.py")
        with self.assertRaises(u.Refused):
            self.run_cli("rollback")

    def test_failed_service_restores_old_code(self):
        self.signed()
        self.fail_restart = True
        with self.assertRaisesRegex(u.Refused, "已恢复"):
            self.run_cli("update")
        self.assertEqual(self.actions, [False, True, True])
        self.assertEqual(self.original, u.snapshot(u.ROOT))
        self.run_cli("update")

    def test_interrupted_swap_recovers_offline(self):
        self.signed()
        with patch.object(u, "health", side_effect=[None, SystemExit()]):
            with self.assertRaises(SystemExit):
                self.run_cli("update")
        self.downloads.clear()
        with self.assertRaisesRegex(u.Refused, "中断"):
            self.run_cli("update")
        self.run_cli("rollback")
        self.assertEqual(self.original, u.snapshot(u.ROOT))

    def test_redirect_trust_boundary(self):
        for target in ("http://github.com/a", "https://example.org/", "https://github.com:443/a",
                       "https://github.com@other.invalid/", "file:///tmp/invalid"):
            with patch.object(u.http.client, "HTTPSConnection") as factory:
                response = factory.return_value.getresponse.return_value
                response.status = 302
                response.getheader.return_value = target
                with self.assertRaises(u.Refused):
                    u.download(u.RELEASES + "latest/download/file", 1024)
                self.assertEqual(factory.call_count, 1)


if __name__ == "__main__":
    unittest.main()
