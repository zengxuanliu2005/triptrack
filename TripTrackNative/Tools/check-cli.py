"""Exercise a disposable main database through the packaged producer and CLI."""
import json
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(dir=root / ".build") as t:
    demo = Path(t)
    # Keep @executable_path/../Frameworks and the demo store inside the disposable copy.
    version, build = (root / "Tools/build-version").read_text().split()
    app = demo / "TripTrack.app"
    shutil.copytree(root / f"build/TripTrack-{version}-{build}.app", app, symlinks=True)
    contents = app / "Contents"
    cli = contents / "Helpers/triptrack"
    assert cli.read_bytes() == (root / "build/bin/triptrack").read_bytes()
    assert b"Sparkle.framework" not in subprocess.check_output(["otool", "-L", cli])
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    assert info["SUFeedURL"] == "https://github.com/zengxuanliu2005/triptrack/releases/latest/download/appcast.xml"
    assert info["SUPublicEDKey"] == (root / "Tools/update-public-key").read_text().strip()
    assert info["SUEnableAutomaticChecks"] is False and info["SUAllowsAutomaticUpdates"] is False
    assert info["SURequireSignedFeed"] and info["SURequireFeedBundleIdentifier"]
    assert info["SUVerifyUpdateBeforeExtraction"] and info["SUSignedFeedFailureExpirationInterval"] == 0
    assert info["SUAllowsPackageUpdates"] is False
    subprocess.run([contents / "MacOS/TripTrack", "--prepare-demo"], cwd=demo, check=True)
    home = demo / "KansaiDemo"
    assert (home / "triptrack.sqlite").is_file()

    def run(*args, payload=None, ok=True):
        result = subprocess.run([cli, "--home", home, *args],cwd=demo,capture_output=True,
                        input=None if payload is None else json.dumps(payload).encode())
        assert (result.returncode==0)==ok, (args[0:2], result.returncode)
        return json.loads(result.stdout if ok else result.stderr)

    trip = run("trips","list")[0]["uuid"]
    dates = run("days","list",trip)
    assert len(dates)==7
    batch = run("staging","create",trip,"public-guide")["batchId"]
    p={"kind":"place","name":"清水寺","city":"京都","dayId":dates[0]["uuid"]}
    for extra in [dict(uuid="unsafe"),dict(syncVersion=5),dict(verified=True),dict(url="file:///")]:
        assert "error" in run("staging","add",batch,payload=p|extra,ok=False)
    assert run("staging","validate",batch)==[]
    assert len(set(run("staging","add",batch,payload=[p,p])["items"]))==1
    assert run("staging","submit",batch,"one")["status"]=="submitted"
    assert run("staging","submit",batch,"one")["uuid"]==batch
    assert len(run("staging","status",batch)["items"])==1
    for verb in ["approve","apply","reject","remove"]:
        assert "error" in run("staging",verb,batch,ok=False)
    assert run("wishlist","list",trip)==[]
    assert run("itinerary","get",dates[0]["uuid"])==[]
    print("CLI process checks passed with the main writer closed.")

    # Send a real JSON-RPC exchange over the installed server's stdin/stdout.
    server = subprocess.Popen([cli, "--home", home, "mcp"], cwd=demo,
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    def rpc(method: str, params: dict, rid: int=1) -> dict:
        server.stdin.write(json.dumps(dict(jsonrpc="2.0",id=rid,method=method,params=params))+"\n")
        server.stdin.flush()
        reply = json.loads(server.stdout.readline())
        assert reply["id"]==rid
        return reply["result"]

    def call(name: str, arguments: dict, ok: bool=True) -> dict:
        result = rpc("tools/call",dict(name=name,arguments=arguments))
        assert bool(result.get("isError")) is not ok, (name,result)
        return json.loads(result["content"][0]["text"]) if ok else result

    try:
        assert rpc("initialize",{"protocolVersion":"2025-06-18","capabilities":{},
                "clientInfo":{"name":"isolated-test","version":"1"}})["protocolVersion"]=="2025-06-18"
        server.stdin.write('{"jsonrpc":"2.0","method":"notifications/initialized"}\n')
        names={t["name"] for t in rpc("tools/list",{})["tools"]}
        assert names=={"list_trips","planning_context","measure_leg","optimize_day","submit_plan","plan_status"}
        assert call("list_trips",{})["trips"][0]["uuid"]==trip
        context=call("planning_context",{"trip":trip})
        assert len(context["days"])==7 and context["stops"]==[] and "members" not in context
        call("measure_leg",{"from":{"placeId":"missing"},"to":{},"mode":"walk"},False)
        route={"start":540,"visits":[{"id":k,"duration":30} for k in "ABC"],
               "minutes":[[0,80,5],[8,0,None],[9,9,0]],"first":"A"}
        assert call("optimize_day",route)["order"]==["A","C","B"]
        # Preserve fixed visit windows, directed travel times and unreachable legs.
        timed={"start":540,"visits":[{"id":"A","duration":30},
               {"id":"B","duration":30,"earliest":600,"latestEnd":630},{"id":"C","duration":15}],
               "first":"A","minutes":[[0,80,10],[8,0,None],[9,5,0]]}
        assert call("optimize_day",timed)==dict(order=["A","C","B"],arrivals=[540,580,600],finish=630,travel=15)
        call("optimize_day",dict(timed,minutes=[[0,None,None],[None,0,5],[None,5,0]]),False)
        proposal={"kind":"booking","category":"train","name":"测试预订","start":"2027-04-05T09:00:00+09:00",
                  "end":"2027-04-05T10:00:00+09:00","origin":{"name":"京都站","city":"京都"},
                  "destination":{"name":"奈良站","city":"奈良"},"schedule":True}
        submission={"trip":trip,"title":"路线一","request":"test-run","items":[proposal]}
        batch_id=call("submit_plan",submission)["uuid"]
        assert call("submit_plan",submission)["uuid"]==batch_id
        call("submit_plan",dict(submission,title="不同内容",items=[p]),False)
        call("submit_plan",dict(submission,request="attempt-confirm",items=[dict(proposal,approved=True)]),False)
        assert call("plan_status",{"batch":batch_id})["items"][0]["decision"]=="pending"
        call("submit_plan",dict(submission,request="fake",items=[dict(p,verified=True)]),False)
        call("preview_approve",{"batch":batch_id},False)
        call("planning_context",{"trip":trip,"file":"/etc/hosts"},False)
        assert call("planning_context",{"trip":trip})==context
        assert run("call","list_trips",payload={})["trips"][0]["uuid"]==trip
        print("MCP stdio: initialize, 6 tools, itinerary optimization, replay, rejection and read-only plan checks passed.")
    finally:
        server.stdin.close()
        server.wait(timeout=5)
