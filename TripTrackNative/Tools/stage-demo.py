"""Create one proposal from public guide notes in an isolated demo. No approvals."""
import json
import pathlib
import subprocess
import sys

root = pathlib.Path(__file__).resolve().parents[1]
cli = root / "build/bin/triptrack"
home = root / "build/KansaiDemo"
if not (home / "triptrack.sqlite").is_file():
    sys.exit("Run Tools/demo.sh first")

def call(*args, body=None):
    output = subprocess.check_output([cli, "--home", home, *args],
        input=None if body is None else json.dumps(body, ensure_ascii=False).encode())
    return json.loads(output)

trip = next(t["uuid"] for t in call("trips","list") if t["name"]=="关西春行")
dates = call("days", "list", trip)
request = "kansai-public-guides-v1"
if any(b.get("requestId")==request for b in call("staging","list",trip)):
    print("This set has already been submitted.")
    sys.exit()
items = json.loads((root/"Fixtures/kansai.json").read_text())
for item in items:
    item["dayId"] = dates[item.pop("day")-1]["uuid"]
batch = call("staging", "create", trip, "Japan Guide · 关西 7 日")["batchId"]
ids = call("staging", "add", batch, body=items)["items"]
review = call("staging", "validate", batch)
assert len(ids)==len(review)==len(items) and all(not p.get("issue") for p in review)
assert call("staging","submit",batch,request)["status"]=="submitted"
assert not call("wishlist","list",trip)
print(len(ids), "proposals staged. The plan is unchanged.")
