"""Build the reviewed server-only artifact from either the working tree or public source."""
import argparse
import hashlib
from pathlib import Path
import sys

sys.dont_write_bytecode = True
from update import archive

SOURCE = Path(__file__).resolve().parents[1] / "TripTrackLab/Shortcuts"

# Re-review changed files before pinning new hashes. Never include an entire checkout.
REVIEWED = {
    "capture.schema.json": "5d6f941ac3c8665d1a9bea397970b26de874f5afc865524d3789d12b746bf390",
    "check.py": "e49bd7c322f9f61c48025fbacaa3a0b3a719a5666b941bf2487fdba8de52e146",
    "expense.schema.json": "0cd33f00408ed0b899d28a9b057ad37f96d51b5295610fb3c5f9127704170efe",
    "receiver/budget.py": "a171a2598f92f27945edd06e7df58787629caa3caf76700c5323446a851da952",
    "receiver/candidate.py": "ac0384a22199d2339e82bf9fc351e704b699b288f1b0d8cd962c672dbbd61521",
    "receiver/cases.py": "155006f5e3f1f6d3476f224e8dfa5f895ebab0e1b0ee4183d96d402719fc5f93",
    "receiver/inbox.py": "34c8a8ebac68328e7ba85911f983bd27f0e1d7d18d310ce3cfdbc5c072273198",
    "receiver/model_job.py": "4ef294933dbebf494740170e5d352b25d0a064f40acb12f5eceeb7f54c3f0454",
    "receiver/public_text.py": "9190e2aa450e252afd1680bbe706e0323a47c3f8321f26b5cb103e4c45a9a04c",
    "receiver/review_job.py": "9c97da06d2e9306091f21c15efcaae0a83e140fbe1481bba9e6863c190e94b14",
    "receiver/store.py": "81a7b9a3704a56903b8f547d072958140868f4bd6c33f441a06879149d86efae",
    "receiver/tickets.py": "3d7e4b97a883c4e04aa4f98c3120cc86fed28db13a51f0d10e7396df3f06f0a3",
    "receiver/wake.py": "280e12637d27942e3d466edde1187e55982aaed1b0dfb133d5016d2996714679",
}


def build(source=SOURCE):
    files = {}
    for name, digest in REVIEWED.items():
        path = source / name
        if path.resolve(strict=True) != path or not path.is_file():
            raise ValueError(f"Unsafe source path: {name}")
        raw = path.read_bytes()
        if name == "receiver/tickets.py" and b"class TicketBox" in raw:
            # Only issue(), serve() and the server entry point belong in the release.
            raw = (raw[:raw.index(b"# No daemon")]
                   + raw[raw.index(b"def issue("):raw.index(b"class TicketBox")]
                   + raw[raw.index(b"if __name__"):])
            raw = raw.replace(b"import subprocess\n", b"").replace(
                b"from store import Box, Conflict", b"from store import Conflict")
        if hashlib.sha256(raw).hexdigest() != digest:
            raise ValueError(f"Review source changes before publishing: {name}")
        files[name] = raw
    return archive(files)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output_zip", type=Path)
    args = parser.parse_args()
    data = build()
    with args.output_zip.open("xb") as stream:
        stream.write(data)
    print(hashlib.sha256(data).hexdigest(), len(data), args.output_zip)
