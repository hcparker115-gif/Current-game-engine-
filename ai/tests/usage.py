"""How much text Current AI hands an AI agent, per typical call. Run against a running editor:
    GODOT=... ai/tests/run_e2e.sh tests/usage.py                    print the table
    USAGE_JSON=now.json GODOT=... ai/tests/run_e2e.sh tests/usage.py   also save it
    USAGE_BASE=base.json ...                                         compare with a saved run
    USAGE_DUMP=dir ...                                               write each reply to dir, to read them

Everything an agent reads costs context: the tool list once per session, then every result. This builds
a fixed scene (a level of ~120 nodes and a 240-line script) and makes the calls an agent typically makes
while working on it. Tokens are estimated as bytes / 4 (typical for JSON with English text); bytes are exact.
Fails only when a call errors, so it can run nightly to watch the trend."""
import json, os, sys, types, urllib.request

PROJ = sys.argv[1]
CONN = json.load(open(os.path.join(PROJ, ".godot/editor/current_ai_connection.json")))
c = types.SimpleNamespace(failed=[], n=0)


def _rpc(method, params=None):
    c.n += 1
    body = json.dumps({"jsonrpc": "2.0", "id": c.n, "method": method, "params": params or {}}).encode()
    req = urllib.request.Request(CONN["url"], body, {"Content-Type": "application/json", "Accept": "application/json, text/event-stream",
                                                     "Authorization": "Bearer " + CONN["token"]}, method="POST")
    with urllib.request.urlopen(req, timeout=120) as r:
        return json.loads(r.read())


c.rpc = _rpc
rows = []


def measure(task, method, payload_bytes):
    rows.append({"task": task, "call": method, "bytes": payload_bytes, "tokens": round(payload_bytes / 4)})


def tool(task, name, **args):
    res = c.rpc("tools/call", {"name": name, "arguments": args})["result"]
    if res.get("isError"):
        print(f"  FAIL {task}: {res['content'][0]['text'][:300]}")
        c.failed.append(task)
    size = sum(len(x.get("text", "")) if x["type"] == "text" else len(x.get("data", "")) for x in res["content"])
    measure(task, name, size)
    if os.environ.get("USAGE_DUMP") and not task.startswith("setup"):
        with open(os.path.join(os.environ["USAGE_DUMP"], task.split(":")[-1].strip().replace(" ", "_") + ".txt"), "w") as f:
            f.write("\n".join(x.get("text", "") for x in res["content"]))
    return res


# --- a scene worth working on -----------------------------------------------------------
tool("setup: create level", "scene_create", path="res://usage_level.tscn", root_type="Node3D")
ops = [{"op": "add", "type": "Node3D", "name": "Props"}, {"op": "add", "type": "Node3D", "name": "Enemies"},
       {"op": "add", "type": "NavigationRegion3D", "name": "Nav"}, {"op": "add", "type": "DirectionalLight3D", "name": "Sun"}]
for i in range(40):
    ops += [{"op": "add", "type": "StaticBody3D", "name": f"Crate{i}", "parent": "Props", "properties": {"position": [i % 8 * 2.0, 0.5, i // 8 * 2.0]}},
            {"op": "add", "type": "MeshInstance3D", "name": "Mesh", "parent": f"Props/Crate{i}", "properties": {"mesh": "new:BoxMesh"}}]
for i in range(12):
    ops += [{"op": "add", "type": "CharacterBody3D", "name": f"Grunt{i}", "parent": "Enemies", "properties": {"position": [i * 1.5, 0, -6]}},
            {"op": "add", "type": "MeshInstance3D", "name": "Body", "parent": f"Enemies/Grunt{i}", "properties": {"mesh": "new:CapsuleMesh"}},
            {"op": "add", "type": "CollisionShape3D", "name": "Shape", "parent": f"Enemies/Grunt{i}", "properties": {"shape": "new:CapsuleShape3D"}}]
tool("setup: build ~120 nodes", "edit", description="usage level", save=True, ops=ops)
body = ["extends CharacterBody3D", "", "## A grunt that walks to the player and swings.", "@export var speed := 4.0", "var target: Node3D", ""]
for i in range(78):
    body += [f"func step_{i}(delta: float) -> void:", f"\tvelocity.x = move_toward(velocity.x, speed * {i % 5}, delta)", ""]
tool("setup: write a 240-line script", "script_write", path="res://grunt.gd", content="\n".join(body) + "\n")

# --- what an agent reads while working ------------------------------------------------------
tools_list = c.rpc("tools/list")["result"]
# Compact separators: what a client actually sends on, not Python's spaced default.
measure("session start: tool list (every session)", "tools/list", len(json.dumps(tools_list, separators=(",", ":"))))
tool("orient: status", "status")
tool("orient: whole scene tree", "scene_tree")
tool("orient: scene tree with properties", "scene_tree", include_properties=True)
tool("orient: whole scene tree (outline)", "scene_tree", format="outline")
tool("orient: scene tree with properties (outline)", "scene_tree", include_properties=True, format="outline")
tool("look at one node", "node_get", node="Enemies/Grunt3")
tool("look up an engine class", "api", **{"class": "CharacterBody3D"})
tool("look up one method", "api", **{"class": "CharacterBody3D", "member": "move_and_slide"})
sha = json.loads(tool("read a script", "script_read", path="res://grunt.gd")["content"][0]["text"])["sha"]
tool("edit one line of it", "script_edit", path="res://grunt.gd", sha=sha, edits=[{"old": "func step_7(", "new": "func step_seven("}])
tool("check the script", "script_check", path="res://grunt.gd")
tool("small scene edit", "edit", ops=[{"op": "set", "node": "Sun", "properties": {"light_energy": 1.5}}])
tool("3D checks on the level", "check", action="run")
tool("spatial: inspect all nodes", "spatial", action="inspect", node=".")
tool("project settings", "project", action="get", keys=["application/config/name"])

# The total counts what an agent following the tool descriptions reads: the outline scene tree,
# not the json one (both are measured; json stays the default for existing clients).
SUPERSEDED = {"orient: whole scene tree", "orient: scene tree with properties"}
measured_rows = [r for r in rows if not r["task"].startswith("setup")]
total = sum(r["tokens"] for r in measured_rows if r["task"] not in SUPERSEDED)
print("| Task | Call | Bytes | ~Tokens |\n|---|---|---:|---:|")
for r in measured_rows:
    note = " (json; not in total)" if r["task"] in SUPERSEDED else ""
    print(f"| {r['task']}{note} | `{r['call']}` | {r['bytes']:,} | {r['tokens']:,} |")
print(f"| **Total** | | | **{total:,}** |")

if os.environ.get("USAGE_JSON"):
    json.dump({"rows": rows, "total_tokens": total}, open(os.environ["USAGE_JSON"], "w"), indent=1)
if os.environ.get("USAGE_BASE"):
    saved = json.load(open(os.environ["USAGE_BASE"]))
    base = {(r["task"]): r for r in saved["rows"]}
    print(f"\nTotal: {saved['total_tokens']:,} -> {total:,} tokens ({(total - saved['total_tokens']) / max(1, saved['total_tokens']) * 100:+.0f}%)")
    print("\n| Task | Before | Now | Change |\n|---|---:|---:|---:|")
    for r in rows:
        b = base.get(r["task"])
        if b and not r["task"].startswith("setup"):
            ch = (r["tokens"] - b["tokens"]) / max(1, b["tokens"]) * 100
            print(f"| {r['task']} | {b['tokens']:,} | {r['tokens']:,} | {ch:+.0f}% |")
print(f"\nUSAGE {'OK' if not c.failed else 'FAILED'} ({len(c.failed)} failed)")
sys.exit(1 if c.failed else 0)
