#!/usr/bin/env python3
"""End-to-end tests for Current AI against a running Godot editor.

Usage: python3 tests/e2e.py <path-to-test_project>
Reads .godot/editor/current_ai_connection.json for the URL and token.
"""
import json, os, re, socket, sys, time, urllib.request, urllib.error

PROJ = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "test_project")
CONN = json.load(open(os.path.join(PROJ, ".godot/editor/current_ai_connection.json")))
URL, TOKEN = CONN["url"], CONN["token"]
passed, failed = 0, []
_id = 0


def http(body, headers=None, token=TOKEN):
    h = {"Content-Type": "application/json", "Accept": "application/json, text/event-stream"}
    if token is not None:
        h["Authorization"] = "Bearer " + token
    h.update(headers or {})
    req = urllib.request.Request(URL, data=json.dumps(body).encode(), headers=h, method="POST")
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            raw = r.read()
            return r.status, (json.loads(raw) if raw else None)
    except urllib.error.HTTPError as e:
        raw = e.read()
        return e.code, (json.loads(raw) if raw else None)


def rpc(method, params=None):
    global _id
    _id += 1
    status, res = http({"jsonrpc": "2.0", "id": _id, "method": method, "params": params or {}})
    assert status == 200, (status, res)
    assert res["id"] == _id, res
    return res


def call(name, **args):
    res = rpc("tools/call", {"name": name, "arguments": args})["result"]
    data = json.loads(res["content"][0]["text"])
    data["_isError"] = res["isError"]
    data["_content"] = res["content"]
    return data


def check(name, cond, detail=""):
    global passed
    if cond:
        passed += 1
        print(f"  ok   {name}")
    else:
        failed.append(name)
        print(f"  FAIL {name}  {str(detail)[:600]}")


def tree_names(node):
    out = [node["path"]]
    for c in node.get("children", []):
        out += tree_names(c)
    return out


print("== security")
s, r = http({"jsonrpc": "2.0", "id": 1, "method": "ping"}, token=None)
check("no token -> 401", s == 401, s)
s, r = http({"jsonrpc": "2.0", "id": 1, "method": "ping"}, token="x" * 64)
check("wrong token -> 401", s == 401, s)
s, r = http({"jsonrpc": "2.0", "id": 1, "method": "ping"}, {"Origin": "https://evil.example"})
check("browser Origin rejected even with token -> 403", s == 403, s)
s, r = http({"jsonrpc": "2.0", "id": 1, "method": "ping"}, {"Host": "evil.example:7820"})
check("DNS-rebinding Host rejected -> 403", s == 403, s)
# Without the token the server answers from the headers alone: it never waits for (or
# buffers) a body, however large the client says it is.
def raw(data, wait=5.0):
    sk = socket.create_connection(("127.0.0.1", int(URL.rsplit(":", 1)[1].split("/")[0])))
    sk.settimeout(wait)
    t0 = time.time()
    try:
        sk.sendall(data)
        got = sk.recv(64)
    except Exception as e:
        got = repr(e).encode()
    sk.close()
    return got, time.time() - t0
got, dt = raw(b"POST / HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: 8000000\r\n\r\n")
check("no token: 401 before the body is sent", got.startswith(b"HTTP/1.1 401") and dt < 3, (got[:30], round(dt, 2)))
got, dt = raw(bytes(range(256)) * 4 + b"\r\n\r\n")
check("binary garbage: answered at once, no hang", got.startswith(b"HTTP/1.1 4") and dt < 3, (got[:30], round(dt, 2)))
# Is the port reachable on a non-loopback interface?
port = int(URL.rsplit(":", 1)[1].split("/")[0])
ext_ip = None
try:
    sk = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); sk.connect(("10.255.255.255", 1)); ext_ip = sk.getsockname()[0]; sk.close()
except Exception:
    pass
if ext_ip and not ext_ip.startswith("127."):
    try:
        socket.create_connection((ext_ip, port), timeout=2).close(); reachable = True
    except OSError:
        reachable = False
    check(f"not reachable from LAN address {ext_ip}", not reachable)

print("== protocol")
init = rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "e2e", "version": "1"}})
check("initialize negotiates version", init["result"]["protocolVersion"] == "2025-06-18", init)
check("server sends instructions", "api" in init["result"].get("instructions", ""))
s, r = http({"jsonrpc": "2.0", "method": "notifications/initialized"})
check("notification -> 202", s == 202, s)
tl = rpc("tools/list")["result"]["tools"]
names = [t["name"] for t in tl]
check(f"tools/list ({len(names)} tools)", len(names) >= 15, names)

def arrays_have_items(schema):
    if isinstance(schema, dict):
        if schema.get("type") == "array" and "items" not in schema:
            return False
        return all(arrays_have_items(v) for v in schema.values())
    if isinstance(schema, list):
        return all(arrays_have_items(v) for v in schema)
    return True
check("every array schema declares items (strict clients like Copilot)", all(arrays_have_items(t["inputSchema"]) for t in tl))
r = call("status", bogus=1)
check("unknown argument rejected", r["_isError"] and "unknown argument" in r["error"], r)

print("== api grounding")
r = call("api", **{"class": "CharacterBody2D"})
check("api class lists move_and_slide", any(m.startswith("move_and_slide(") for m in r["methods"]), r)
r = call("api", **{"class": "KinematicBody2D"})
check("Godot 3 class -> rename hint", r["_isError"] and "CharacterBody2D" in r["error"], r)
r = call("api", **{"class": "Node2D", "member": "positon"})
check("typo member -> did you mean", r["_isError"] and "position" in r["error"], r)
r = call("api", **{"class": "CharacterBody2D", "member": "velocity"})
check("member lookup searches parents", r.get("kind") == "property" and "Vector2" in r["signature"], r)
r = call("api", search="raycast")
check("search finds RayCast2D", "RayCast2D" in r["classes"], r)

print("== scenes + atomic edit")
for f in ["player.tscn", "player.gd"]:
    p = os.path.join(PROJ, f)
    if os.path.exists(p):
        os.remove(p)
r = call("scene_create", path="res://player.tscn", root_type="CharacterBody2D", root_name="Player")
check("scene_create", not r["_isError"] and r["root"]["type"] == "CharacterBody2D", r)
r = call("scene_create", path="res://player.tscn", root_type="Node2D")
check("scene_create refuses overwrite", r["_isError"], r)
r = call("scene_create", path="/etc/passwd.tscn", root_type="Node2D")
check("absolute path outside project rejected", r["_isError"], r)
r = call("scene_create", path="res://../escape.tscn", root_type="Node2D")
check("path traversal rejected", r["_isError"], r)

r = call("edit", description="Build player", ops=[
    {"op": "add", "type": "Sprite2D", "name": "Sprite", "properties": {"position": "Vector2(0, -16)", "modulate": "#ff8800"}},
    {"op": "add", "type": "CollisionShape2D", "name": "Hitbox", "properties": {"shape": "new:CapsuleShape2D", "shape:radius": 12}},
    {"op": "add", "type": "Node2D", "parent": "Sprite", "name": "Muzzle", "properties": {"position": [8, 0]}},
])
check("edit batch applied", not r["_isError"] and len(r["applied"]) == 3, r)
tree = call("scene_tree")
check("nested add under node added in same batch", "Sprite/Muzzle" in tree_names(tree["tree"]), tree)
n = call("node_get", node="Hitbox", properties=["shape"])
check("sub-resource created", "CapsuleShape2D" in str(n["properties"]["shape"]), n)
n = call("node_get", node="Sprite")
check("values verified: modulate", n["properties"].get("modulate", "").startswith("Color(1, 0.53"), n)

before = tree_names(call("scene_tree")["tree"])
r = call("edit", ops=[
    {"op": "add", "type": "Label", "name": "ShouldNotExist"},
    {"op": "set", "node": "Sprite", "properties": {"modulate": "not-a-color"}},
])
after = tree_names(call("scene_tree")["tree"])
check("invalid batch -> error, NOTHING applied (atomic)", r["_isError"] and before == after and "Nothing was changed" in r["error"], r)
r = call("edit", ops=[{"op": "set", "node": "Sprite", "properties": {"positon": [1, 2]}}])
check("unknown property -> did you mean", r["_isError"] and "position" in r["error"], r)
r = call("edit", ops=[{"op": "add", "type": "KinematicBody2D"}])
check("Godot 3 node type -> rename hint", r["_isError"] and "CharacterBody2D" in r["error"], r)
r = call("edit", ops=[{"op": "set", "node": "Nope", "properties": {"visible": False}}])
check("missing node -> error", r["_isError"] and "not found" in r["error"], r)
r = call("edit", ops=[{"op": "add", "type": "Sprite2D", "name": "Sprite"}])
check("duplicate name rejected (no silent rename)", r["_isError"] and "already has a child" in r["error"], r)
r = call("edit", ops=[{"op": "set", "node": "Sprite", "properties": {"texture_filter": "nearest"}}])
check("enum by name", not r["_isError"], r)

r = call("edit", description="Hide sprite", ops=[{"op": "set", "node": "Sprite", "properties": {"visible": False}}])
r = call("undo")
check("undo reverts AI action", r.get("undone") == "AI: Hide sprite", r)
n = call("node_get", node="Sprite", properties=["visible"])
check("value restored after undo", n["properties"]["visible"] is True, n)

print("== scripts")
bad = "extends CharacterBody2D\n\nfunc _physics_process(delta):\n\tvelocity.y += gravity * delta\n\tmove_and_slide(velocity)\n"
r = call("script_write", path="res://player.gd", content=bad)
check("broken GDScript refused, nothing written", r["_isError"] and not os.path.exists(os.path.join(PROJ, "player.gd")), r)
check("compile errors have line numbers", any(e.get("line", -1) > 0 for e in r.get("compile_errors", [])), r)
good = """extends CharacterBody2D

signal jumped

const SPEED := 200.0
const JUMP := -400.0
var gravity: float = ProjectSettings.get_setting("physics/2d/default_gravity")


func _physics_process(delta: float) -> void:
\tif not is_on_floor():
\t\tvelocity.y += gravity * delta
\tif Input.is_action_just_pressed("jump"):
\t\tvelocity.y = JUMP
\t\tprint("PLAYER_JUMPED")
\t\tjumped.emit()
\tmove_and_slide()


func _ready() -> void:
\tprint("E2E_CTRL\\u0001\\u001b[31mred\\u001b[0m")
"""
r = call("script_write", path="res://player.gd", content=good)
check("valid script written", not r["_isError"] and r.get("compile_checked") is True, r)
sha = r.get("sha")
r = call("script_write", path="res://Hello.cs", content="public partial class Hello : Godot.Node { }\n")
check("C# written but marked not compile-checked", not r["_isError"] and r.get("compile_checked") is False and "C#" in r.get("note", ""), r)
r = call("script_check", path="res://Hello.cs")
check("script_check refuses C# with a clear reason", r["_isError"] and "not compile-checked" in r["error"], r)
r = call("script_write", path="res://player.gd", content=good + "\n")
check("overwrite without sha refused", r["_isError"] and "sha" in r["error"], r)
rd = call("script_read", path="res://player.gd")
check("script_read sha matches", rd["sha"] == sha, rd)
r = call("script_edit", path="res://player.gd", sha=sha, edits=[{"old": "const SPEED := 200.0", "new": "const SPEED := 250.0"}])
check("script_edit applied", not r["_isError"] and "250.0" in open(os.path.join(PROJ, "player.gd")).read(), r)
r = call("script_edit", path="res://player.gd", sha=sha, edits=[{"old": "250", "new": "300"}])
check("stale sha refused", r["_isError"] and "changed since" in r["error"], r)
cls = "class_name E2EThing\nextends Node\n\n\nfunc hello() -> int:\n\treturn 1\n"
r = call("script_write", path="res://e2e_thing.gd", content=cls)
check("class_name script written", not r["_isError"], r)
time.sleep(2)  # let the editor's filesystem scan register the global class
r = call("script_write", path="res://e2e_thing.gd", content=cls + "\n", sha=r.get("sha"))
check("rewriting a class_name script is not 'hides a global script class'", not r["_isError"], r)
r = call("script_check", path="res://e2e_thing.gd")
check("script_check on a registered class_name script passes", not r["_isError"] and r.get("ok") is True, r)
r = call("edit", description="Attach a class_name script", ops=[
    {"op": "add", "type": "Node", "name": "Thing"},
    {"op": "attach_script", "node": "Thing", "script": "res://e2e_thing.gd"},
])
check("edit attaches a registered class_name script", not r["_isError"], r)
call("undo")
r = call("script_check", content="extends Node\nfunc f(:\n")
check("script_check reports errors", r["ok"] is False and len(r["errors"]) > 0, r)

r = call("edit", description="Wire player", ops=[
    {"op": "attach_script", "node": ".", "script": "res://player.gd"},
    {"op": "add", "type": "Timer", "name": "Cooldown"},
    {"op": "connect", "node": "Cooldown", "signal": "timeout", "target": ".", "method": "on_cooldown"},
    {"op": "group", "node": ".", "group": "player"},
])
check("attach script + connect + group", not r["_isError"], r)
check("connect warns about missing method", "warning" in json.dumps(r["applied"]), r)
r = call("scene_save")
check("scene_save", not r["_isError"], r)
txt = open(os.path.join(PROJ, "player.tscn")).read()
check("saved .tscn has nodes, script, connection, group",
      all(s in txt for s in ['name="Muzzle"', 'player.gd', '[connection signal="timeout"', 'groups=["player"]']), txt)

print("== project settings + input map")
r = call("project", action="set", settings={"application/config/name": "Current AI Test"})
check("project set + verify", not r["_isError"], r)
r = call("project", action="set", settings={"display/window/size/viewport_widht": 1280})
check("unknown setting -> did you mean, nothing changed", r["_isError"] and "viewport_width" in r["error"], r)
r = call("project", action="set_inputs", inputs={"jump": ["Space", "W"], "e2e_select": ["mouse:left"]})
check("set_inputs", not r["_isError"] and r["actions"]["jump"] == ["Space", "W"], r)
r = call("project", action="set_inputs", inputs={"bad": ["NotAKey"]})
check("bad key rejected", r["_isError"], r)
r = call("project", action="inputs")
check("inputs lists actions", "e2e_select" in r["actions"], r)

print("== play-test loop")
check("plugin registered the missing CurrentAIRuntime autoload",
      "CurrentAIRuntime=" in open(os.path.join(PROJ, "project.godot")).read())
r = call("scene_open", path="res://main.tscn")
check("scene_open main", not r["_isError"], r)
r = call("edit", description="Add player and floor", save=True, ops=[
    {"op": "instance", "scene": "res://player.tscn", "name": "Player", "properties": {"position": [100, 100]}},
    {"op": "add", "type": "StaticBody2D", "name": "Floor", "properties": {"position": [100, 300]}},
    {"op": "add", "type": "CollisionShape2D", "parent": "Floor", "name": "Shape",
     "properties": {"shape": "new:RectangleShape2D", "shape:size": [800, 20]}},
])
check("instance + floor", not r["_isError"], r)
r = call("run", wait_ms=20000)
check("run: game started and runtime connected", r.get("runtime_connected") is True, r)
if r.get("runtime_connected"):
    cursor = r["log_cursor"]
    g = call("game", action="tree")
    check("game tree shows Player", "Player" in json.dumps(g), g)
    call("game", action="wait", ms=1500)
    p1 = call("game", action="get", node="Player", properties=["position", "velocity"])
    check("player fell onto floor (live physics)", "Vector2(100, 2" in str(p1["values"]["position"]), p1)
    r = call("game", action="input", events=[{"action": "jump", "hold_ms": 100}])
    check("inject jump", not r["_isError"], r)
    r = call("game", action="input", events=[{"action": "fly"}])
    check("undefined action -> helpful error", r["_isError"] and "jump" in r["error"], r)
    call("game", action="wait", physics_frames=10)
    lg = call("logs", since=cursor, source="game")
    check("game print() reaches logs", any("PLAYER_JUMPED" in e["message"] for e in lg["entries"]), lg)
    check("control chars and ANSI colour in game output survive as valid JSON",
          any("E2E_CTRL\x01red" in e["message"] for e in lg["entries"]), lg)
    lg2 = call("logs", since=lg["cursor"])
    check("cursor returns only new lines", all(e["seq"] > lg["cursor"] for e in lg2["entries"]), lg2)
    ss = call("game", action="screenshot")
    imgs = [c for c in ss["_content"] if c["type"] == "image"]
    if imgs:
        import base64
        open(os.path.join(os.path.dirname(__file__), "last_screenshot.png"), "wb").write(base64.b64decode(imgs[0]["data"]))
    # Windows and macOS always have a display; Linux has one when DISPLAY is set (e.g. Xvfb).
    if os.environ.get("DISPLAY") or sys.platform in ("win32", "darwin"):
        check("screenshot returns a PNG of the live game", len(imgs) == 1 and imgs[0]["mimeType"] == "image/png", ss)
    else:
        check("headless screenshot gives a clear reason", ss["_isError"] and "headless" in ss["error"], ss)
    r = call("game", action="get", node=".", properties=["get_children"])
    check("live get: method name -> error, not garbage", r["_isError"] and "method" in r["error"], r)
    r = call("game", action="get", node="Player", properties=["position:x", "velocity:y"])
    check("live get: sub-properties", not r["_isError"] and isinstance(r["values"]["position:x"], (int, float)), r)
    r = call("game", action="set", time_scale=2)
    check("live set time_scale", r.get("time_scale") == 2, r)
    call("game", action="set", time_scale=1)
    r = call("game", action="input", events=[{"click": [100, 100], "button": "right"}, {"drag": [[10, 10], [200, 200]]}, {"key": "Space", "hold_ms": 50}])
    check("right-click, drag, held key", not r["_isError"] and len(r["done"]) == 3, r)
    errs = call("logs", since=0, levels=["script_error"])
    check("compile checks don't pollute the project log", not any("gdscript://" in str(e.get("file", "")) for e in errs["entries"]), errs)
    r = call("game", action="perf", ms=800)
    check("perf: frame-time percentiles", not r["_isError"] and r["frames"] > 5 and r["frame_ms"]["p95"] >= r["frame_ms"]["p50"], r)
    call("game", action="wait", ms=1000)
    r = call("game", action="call", node="Player", method="is_on_floor")
    check("live call: method result", not r["_isError"] and r["result"] is True, r)
    r = call("game", action="call", node="Player", method="no_such_method")
    check("live call: missing method -> error", r["_isError"] and "no method" in r["error"], r)
    r = call("game", action="call", node="Player", method="is_on_floor", args=[1, 2])
    check("live call: too many args -> error", r["_isError"] and "at most" in r["error"], r)
    r = call("game", action="watch", node="Player", properties=["position:y", "velocity"], ms=500, every_ms=100)
    check("watch: time series and summary", not r["_isError"] and r["samples"] >= 4 and "Player:position:y" in r["summary"]
          and len(r["values"]["Player:velocity"]) == r["samples"], r)
    r = call("game", action="check", node="Player", property="position:y", op=">", value=0)
    check("check: passes", not r["_isError"] and r["ok"] is True, r)
    r = call("game", action="check", node="Nope", op="missing")
    check("check: missing node", not r["_isError"] and r["ok"] is True, r)
    r = call("game", action="until", node="Player", property="position:y", op="<", value=-100000, timeout_ms=300)
    check("until: times out with the last value", not r["_isError"] and r["ok"] is False and r["waited_ms"] >= 300 and "actual" in r, r)
    r = call("stop")
    check("stop", r.get("stopped") is True, r)

    floor_y = float(p1["values"]["position"].split(",")[1].strip(" )"))
    has_display = bool(os.environ.get("DISPLAY")) or sys.platform in ("win32", "darwin")
    steps = [
        {"label": "settle", "wait": {"ms": 800}},
        {"label": "on the floor", "call": {"node": "Player", "method": "is_on_floor"}},
        {"label": "jump", "input": [{"action": "jump", "hold_ms": 50}]},
        {"label": "rises", "until": {"node": "Player", "property": "position:y", "op": "<", "value": floor_y - 30, "timeout_ms": 2000}},
        {"label": "lands again", "until": {"node": "Player", "property": "velocity:y", "op": "==", "value": 0, "timeout_ms": 3000}},
        {"perf": {"ms": 300, "max_p95_ms": 1000}},
    ] + ([{"screenshot": {"max_width": 320}}] if has_display else [])
    r = call("playtest", steps=steps, save_as="res://tests/playtests/jump.json")
    check("playtest: passes, saves the scenario", not r["_isError"] and r["passed"] is True and r["saved_as"] == "res://tests/playtests/jump.json"
          and len(r["steps"]) == len(steps) and r["summary"].startswith("PASSED"), r)
    if has_display:
        check("playtest: screenshot attached", sum(1 for c in r["_content"] if c["type"] == "image") == 1, r)
    r = call("playtest", file="res://tests/playtests/jump.json")
    check("playtest: re-run from file", not r["_isError"] and r["passed"] is True, r)
    r = call("playtest", steps=[{"wait": {"ms": 200}}, {"label": "impossible", "check": {"node": "Player", "property": "position:y", "op": "<", "value": -100000}}, {"wait": {"ms": 100}}])
    check("playtest: failing check reported", not r["_isError"] and r["passed"] is False and r["failed_step"] == 2
          and "impossible" in r["summary"] and len(r["steps"]) == 2, r)
    r = call("playtest", steps=[{"jump": {}}])
    check("playtest: bad step rejected before launch", r["_isError"] and "step 1" in r["error"], r)
    r = call("playtest", file="res://nope.json")
    check("playtest: missing file", r["_isError"] and "no scenario" in r["error"], r)


print("== 3D: spatial, edit helpers, check, changeset, view (experimental)")
def expand(name):
    """'Props/Crate{0..2}/Mesh' -> the three names it stands for (Current AI's folded runs)."""
    m = re.match(r"^(.*)\{(\d+)\.\.(\d+)\}(.*)$", name)
    return [f"{m[1]}{i}{m[4]}" for i in range(int(m[2]), int(m[3]) + 1)] if m else [name]


def flat(r):
    """A check report's findings one per node, whether grouped (the default) or not (detail=full)."""
    out = []
    for f in r.get("findings", []):
        base = {k: v for k, v in f.items() if k not in ("nodes", "items", "count", "more")}
        if "items" in f:
            out += [{**base, **it} for it in f["items"]]
        elif "nodes" in f:
            out += [{**base, "node": n} for g in f["nodes"] for n in expand(g)]
        else:
            out.append(f)
    return out


def body(name, size, pos, kind="StaticBody3D", parent="."):
    ops = [{"op": "add", "type": kind, "name": name, "parent": parent, "properties": {"position": pos}},
           {"op": "add", "type": "MeshInstance3D", "parent": (name if parent == "." else parent + "/" + name), "name": "Mesh",
            "properties": {"mesh": "new:BoxMesh", "mesh:size": size}}]
    if kind == "StaticBody3D":
        ops.append({"op": "add", "type": "CollisionShape3D", "parent": (name if parent == "." else parent + "/" + name), "name": "Shape",
                    "properties": {"shape": "new:BoxShape3D", "shape:size": size}})
    return ops
r = call("scene_create", path="res://room3d.tscn", root_type="Node3D")
check("3D scene created", not r["_isError"], r)
r = call("edit", description="Build the room", save=True, ops=
    body("Floor", [10, 0.2, 10], [0, -0.1, 0]) + body("Crate", [1, 1, 1], [2, 0.8, 2]) + body("Crate2", [1, 1, 1], [-2, 0.5, 2])
    + body("WallL", [2, 3, 0.2], [-1.25, 1.5, -4]) + body("WallR", [2, 3, 0.2], [1.25, 1.5, -4])
    + [{"op": "group", "node": "Floor", "group": "ground"},
       {"op": "add", "type": "Marker3D", "name": "Door", "properties": {"position": [0, 0, -4]}},
       {"op": "group", "node": "Door", "group": "doorway"},
       {"op": "add", "type": "Camera3D", "name": "Cam", "properties": {"position": [0, 2, 8]}},
       {"op": "add", "type": "NavigationRegion3D", "name": "Nav"}])
check("room built through edit", not r["_isError"], r)
tl = rpc("tools/list")["result"]["tools"]
exp = {t["name"] for t in tl if t.get("_meta", {}).get("thecurrent/experimental")}
check("experimental tools are flagged in tools/list", {"spatial", "view", "changeset", "check"} <= exp and "edit" not in exp, exp)

r = call("spatial", action="ground", node="Crate")
check("spatial ground: floating crate, 0.3 m gap", r.get("status") == "floating" and abs(r["gap"] - 0.3) < 1e-3 and r["geometry"] == "mesh", r)
r = call("spatial", action="ground", node="Crate2")
check("spatial ground: resting crate", r.get("status") == "resting", r)
r = call("spatial", action="measure", node="Crate", other="Crate2")
check("spatial measure: distance between crates", not r["_isError"] and "distance" in json.dumps(r), r)
r = call("spatial", action="raycast", **{"from": [2, 5, 2], "to": [2, -5, 2]}, using="physics")
check("spatial raycast (physics) hits the crate's collider", r.get("hit") and "Crate" in json.dumps(r), r)
r = call("spatial", action="clearance", at=[0, 0, -4], size=[0.6, 1.8, 0.05])
check("spatial clearance: 0.5 m doorway blocks a 0.6 m agent", r.get("clear") is False and len(r.get("blocked_by", [])) == 2, r)
r = call("spatial", action="inspect", node=".", fields=["bounds"], limit=3)
check("spatial inspect pages", not r["_isError"] and len(r["nodes"]) == 3, r)

r = call("edit", dry_run=True, ops=[{"op": "snap", "node": "Crate"}])
g = call("spatial", action="ground", node="Crate")
check("edit dry_run reports, changes nothing", r.get("dry_run") is True and g.get("status") == "floating", [r, g])
r = call("edit", ops=[{"op": "snap", "node": "Crate"}, {"op": "align", "nodes": ["Crate", "Crate2"], "axis": "z"}])
check("helpers refuse a node already moved in the same batch", r["_isError"] and "separate edit" in r["error"], r)

path3d = os.path.join(PROJ, "room3d.tscn")
r = call("check", action="list")
check("check list: every check states its evidence class", all(c["evidence"] in ("deterministic", "heuristic") for c in r["checks"]), r)
r = call("check", action="run", save_as="res://tests/checks/room3d.json")
found = {(f["check"], f["node"]) for f in flat(r)}
check("check finds the floating crate and the tight doorway",
      ("ground_contact", "Crate") in found and ("doorway_clearance", "Door") in found and r["result"] == "fail", r)
check("check: no false positives on the resting crate, floor or walls",
      not any(n in ("Crate2", "Floor", "WallL", "WallR") for c, n in found if c != "missing_resources"), found)
check("check report saved", os.path.exists(os.path.join(PROJ, "tests/checks/room3d.json")), r)
r = call("check", action="run", checks=["navigation"], overrides={"agent": {"radius": 0.2}})
check("check: profile override (narrower agent fits)", r.get("result") == "pass", r)
r = call("check", action="run", checks=["ground_contact"],
         overrides={"exceptions": [{"check": "ground_contact", "node": "Crate", "reason": "test"}]})
check("check: exception waives a finding", r.get("result") == "pass" and r["waived"][0]["node"] == "Crate", r)
r = call("check", action="run", overrides={"colour": 1})
check("check: unknown profile key rejected", r["_isError"] and "colour" in r["error"], r)

# Fix inside a changeset, then commit.
r = call("changeset", action="begin", label="Fix the floating crate")
check("changeset begin", not r["_isError"], r)
r = call("edit", description="Snap crate", save=True, ops=[{"op": "snap", "node": "Crate"}])
check("snap the floating crate", not r["_isError"] and abs(r["applied"][0]["moved_y"] + 0.3) < 1e-3, r)
r = call("check", action="run", baseline="res://tests/checks/room3d.json")
check("check vs baseline: crate fixed, no regressions",
      r["baseline"]["regressions"] == [] and any("Crate" in m for m in r["baseline"]["fixed"]), r)
r = call("changeset", action="commit")
check("changeset commit lists the scene", any(f["path"] == "res://room3d.tscn" for f in r["committed"]["files"]), r)
good = open(path3d, "rb").read()

# A bad change across several tools, rolled back as one.
call("changeset", action="begin", label="A bad idea")
r = call("edit", description="Sink the crate", save=True, ops=[{"op": "set", "node": "Crate", "properties": {"position": [2, 0.2, 2]}}])
check("bad edit applied", not r["_isError"], r)
r = call("script_write", path="res://cs_new/extra.gd", content="extends Node\n")
check("changeset: script written", not r["_isError"], r)
r = call("project", action="set", settings={"application/config/description": "changeset test"})
check("changeset: setting changed", not r["_isError"], r)
r = call("check", action="run", baseline="res://tests/checks/room3d.json")
check("check vs baseline catches the regression", r["result"] == "regressed" and any("Crate" in m for m in r["baseline"]["regressions"]), r)
r = call("changeset", action="status")
check("changeset status", r.get("open") is True and len(r["files"]) == 3, r)
r = call("changeset", action="rollback")
check("rollback: undone, restored, removed", not r["_isError"] and "res://cs_new/extra.gd" in r["removed"]
      and "res://room3d.tscn" in r["restored"] and len(r["undone"]) == 1, r)
check("rollback: scene file byte-for-byte", open(path3d, "rb").read() == good)
check("rollback: created files and folders gone", not os.path.exists(os.path.join(PROJ, "cs_new")))
g = call("spatial", action="ground", node="Crate")
check("rollback: the edited scene in memory is back too", g.get("status") == "resting", g)
r = call("project", action="get", keys=["application/config/description"])
check("rollback: project setting reverted", r["settings"]["application/config/description"] != "changeset test", r)
r = call("changeset", action="rollback")
check("rollback with nothing open -> error", r["_isError"], r)

# Navigation, framing, visibility.
r = call("spatial", action="reach", **{"from": [-3, 0, 3], "to": [3, 0, 3]})
check("reach before baking -> clear error", r["_isError"] and "bake" in r["error"], r)
r = call("edit", ops=[{"op": "bake_navigation", "node": "Nav", "source": "scene", "agent": {"radius": 0.3}}])
check("bake_navigation", not r["_isError"] and r["applied"][0]["polygons"] > 0, r)
r = call("spatial", action="reach", **{"from": [-3, 0, 3], "to": [3, 0, 3]})
check("reach across the room", r.get("reachable") is True and r["path_length"] > 5.9, r)
r = call("edit", ops=[{"op": "frame", "node": "Cam", "of": "Crate", "view": "front"}])
check("frame the camera on the crate", not r["_isError"], r)
r = call("spatial", action="visible", node="Crate", camera="Cam")
check("crate visible from the framed camera", r.get("in_camera_view") is True and r["fraction"] > 0.5, r)
r = call("undo")
check("undo reverts the 3D helper", not r["_isError"], r)

# A 0.3 m plate: a navmesh baked to climb 0.4 m walks agents onto it; a body that steps 0.15 m can't follow.
r = call("edit", ops=body("Plate", [3, 0.3, 3], [-2.5, 0.15, -1]) + [{"op": "bake_navigation", "node": "Nav", "source": "scene", "agent": {"radius": 0.3, "climb": 0.4}}])
check("plate added, baked to climb 0.4 m", not r["_isError"], r)
r = call("check", action="run", checks=["navigation_steps"], overrides={"agent": {"step": 0.15}})
lip = [f for f in flat(r) if f["check"] == "navigation_steps"]
check("navigation_steps: the plate's 0.3 m lip is found",
      r.get("result") == "fail" and lip and abs(lip[0]["measured"]["rise"] - 0.3) < 0.03 and "Plate" in lip[0]["measured"]["collider"]
      and all(-4.1 < f["measured"]["at"][0] < -0.9 and -2.6 < f["measured"]["at"][2] < 0.6 for f in lip), r)
r = call("check", action="run", checks=["navigation_steps"], overrides={"agent": {"step": 0.35}})
check("navigation_steps: a body that steps 0.35 m passes", r.get("result") == "pass", r)
r = call("edit", ops=[{"op": "bake_navigation", "node": "Nav", "source": "scene", "agent": {"radius": 0.3, "climb": 0.1}}])
r = call("check", action="run", checks=["navigation_steps"], overrides={"agent": {"step": 0.15}})
check("navigation_steps: re-baked to climb 0.1 m, the plate is cut off and the check passes", r.get("result") == "pass", r)
r = call("spatial", action="reach", **{"from": [-3, 0, 3], "to": [3, 0, 3]})
check("reach across the room still works after the re-bake", r.get("reachable") is True, r)

# The re-bake left the plate's top as a walkable island no path reaches.
r = call("check", action="run", checks=["navigation_islands"])
isl = flat(r)
check("navigation_islands: the plate's top is an island cut off from the floor (info: nothing spawns there)",
      r.get("result") == "pass" and len(isl) == 1 and isl[0]["severity"] == "info" and isl[0]["node"] == "Nav" and 2.0 < isl[0]["measured"]["area"] < 9.0
      and -4.0 < isl[0]["measured"]["at"][0] < -1.0 and 0.15 < isl[0]["measured"]["at"][1] - isl[0]["measured"]["main_at"][1] < 0.6
      and isl[0]["measured"]["main_area"] > 20, r)
r = call("check", action="run", checks=["navigation_islands"], overrides={"island_min_area": 50})
check("navigation_islands: islands under island_min_area are not reported", r.get("result") == "pass" and not flat(r), r)
r = call("check", action="run", checks=["navigation_islands"], overrides={"severity": {"navigation_islands": "warning"}})
check("navigation_islands: a profile severity applies to islands too", r.get("result") == "warn", r)
r = call("edit", ops=[{"op": "add", "type": "Marker3D", "name": "Spawn", "properties": {"position": [-2.5, 0.3, -1]}},
                      {"op": "group", "node": "Spawn", "group": "spawn"}])
r = call("check", action="run", checks=["navigation_islands"], overrides={"island_min_area": 50})
check("navigation_islands: a spawn marker on an island is an error, however small the island",
      r.get("result") == "fail" and [f["node"] for f in flat(r)] == ["Spawn"] and flat(r)[0]["severity"] == "error", r)
r = call("edit", ops=[{"op": "add", "type": "NavigationLink3D", "name": "Ladder",
                       "properties": {"start_position": [-0.2, 0, -1], "end_position": [-2.0, 0.3, -1]}}])
r = call("check", action="run", checks=["navigation_islands"])
check("navigation_islands: a NavigationLink3D joins the island to the floor", r.get("result") == "pass" and not flat(r), r)
r = call("check", action="run", checks=["navigation_islands"], overrides={"island_min_area": "big"})
check("navigation_islands: island_min_area must be a number", r["_isError"] and "island_min_area" in r["error"], r)
call("undo")
r = call("undo")
check("spawn marker and link removed again", not r["_isError"] and call("scene_tree", root="Spawn")["_isError"], r)

# Bodies bigger than the bake: paths run too close to walls for them.
r = call("edit", ops=[
    {"op": "add", "type": "CharacterBody3D", "name": "Brute", "properties": {"position": [3, 1.2, 3]}},
    {"op": "add", "type": "CollisionShape3D", "name": "Shape", "parent": "Brute", "properties": {"shape": "new:CapsuleShape3D", "shape:radius": 0.6, "shape:height": 2.4}},
    {"op": "add", "type": "NavigationAgent3D", "name": "Agent", "parent": "Brute"},
    {"op": "add", "type": "CharacterBody3D", "name": "Kid", "properties": {"position": [-3, 0.7, 3]}},
    {"op": "add", "type": "CollisionShape3D", "name": "Shape", "parent": "Kid", "properties": {"shape": "new:CapsuleShape3D", "shape:radius": 0.45, "shape:height": 1.4}},
    {"op": "add", "type": "NavigationAgent3D", "name": "Agent", "parent": "Kid"}])
check("two agents added (a brute and a kid)", not r["_isError"], r)
r = call("check", action="run", checks=["navigation_fit"])
fit = flat(r)
m = fit[0]["measured"] if len(fit) == 1 else {}
check("navigation_fit: the brute is wider and taller than the bake, the kid fits (0.3 m bakes as two 0.25 m cells)",
      r.get("result") == "fail" and len(fit) == 1 and fit[0]["node"] == "Brute" and abs(m["body_radius"] - 0.6) < 1e-3
      and abs(m["body_height"] - 2.4) < 1e-3 and abs(m["baked_radius"] - 0.5) < 1e-3 and abs(m["baked_height"] - 1.5) < 1e-3
      and m["region"] == "Nav" and "agent_radius >= 0.60" in fit[0]["fix"], r)
r = call("check", action="run", checks=["navigation_fit"], overrides={"agents": [{"name": "ogre", "radius": 0.9, "height": 1.2}]})
check("navigation_fit: a profile agent (spawned at runtime) is checked too",
      any(f["node"] == "agent 'ogre' (profile)" and f["measured"]["body_radius"] == 0.9 for f in flat(r)), r)
r = call("check", action="run", checks=["navigation_fit"], overrides={"agents": [{"name": "ghost", "radius": 0.2, "height": 1, "regions": ["NoSuchNav"]}]})
check("navigation_fit: an agent with no region to path on is a warning",
      any(f["node"] == "agent 'ghost' (profile)" and f["severity"] == "warning" for f in flat(r)), r)
r = call("check", action="run", checks=["navigation_fit"], overrides={"agents": [{"name": "x", "radius": 1, "height": 2, "size": 3}]})
check("navigation_fit: unknown agent key rejected", r["_isError"] and "size" in r["error"], r)
r = call("undo")
check("agents removed again", not r["_isError"] and call("scene_tree", root="Brute")["_isError"], r)

# Replies sized for an agent: repeated findings grouped, identical siblings folded, defaults left out.
r = call("edit", ops=[{"op": "add", "type": "Node3D", "name": "Shelf"}]
         + [o for i in range(4) for o in body(f"Box{i}", [0.4, 0.4, 0.4], [3 + i * 0.5, 2.5, -2], parent="Shelf")])
check("four floating boxes on a shelf", not r["_isError"], r)
r = call("check", action="run", checks=["ground_contact"])
g = [f for f in r.get("findings", []) if f.get("count")]
check("check groups the four boxes into one finding with a folded node list",
      len(g) == 1 and g[0]["count"] == 4 and g[0]["nodes"] == ["Shelf/Box{0..3}"] and "fix" in g[0]
      and sorted(f["node"] for f in flat(r) if f["node"].startswith("Shelf")) == [f"Shelf/Box{i}" for i in range(4)], r)
check("grouped check lists limitations only for checks that passed", r.get("limitations") == [], r)
full = call("check", action="run", checks=["ground_contact"], detail="full")
check("check detail=full lists each finding and every limitation",
      len([f for f in full["findings"] if f["node"].startswith("Shelf/")]) == 4 and full["limitations"] != []
      and len(json.dumps(r)) < len(json.dumps(full)), full)
t = call("scene_tree", format="outline")
check("scene_tree outline folds identical siblings",
      not t["_isError"] and "    Box{0..3} (StaticBody3D) x4\n      Mesh (MeshInstance3D)\n      Shape (CollisionShape3D)" in t["outline"]
      and t["node_count"] == call("scene_tree")["node_count"], t)
tp = call("scene_tree", format="outline", include_properties=True)
check("scene_tree outline with properties: each member's own, no redundant transform",
      "      = Box2 | position=Vector3(4, 2.5, -2)" in tp["outline"] and "transform=" not in tp["outline"], tp)
i = call("spatial", action="inspect", node="Shelf", max_depth=1)
b0 = i["nodes"][1]
check("spatial inspect leaves out identity rotation/scale and the bounds centre, and says so",
      b0["path"] == "Shelf/Box0" and "rotation" not in b0 and "scale" not in b0 and set(b0["bounds"]) == {"min", "max", "size"}
      and "omitted" in i, i)
r = call("undo")
check("shelf removed again", not r["_isError"] and call("scene_tree", root="Shelf")["_isError"], r)

# Rendering.
if os.environ.get("DISPLAY") or sys.platform in ("win32", "darwin"):
    r = call("view", views=["three_quarter", "top", "camera:Cam"], mode="clay", size=[256, 192])
    imgs = [c for c in r["_content"] if c["type"] == "image"]
    check("view: three PNGs with measurements", not r["_isError"] and len(imgs) == 3
          and all(0.05 < v["coverage"] <= 1 for v in r["views"]), r)
    r = call("view", views=["front"], node="Crate", mode="silhouette", size=[64, 64])
    check("view: silhouette framed on one node fills the frame", not r["_isError"] and r["views"][0]["coverage"] > 0.3, r)
else:
    r = call("view")
    check("view without a display gives a clear reason", r["_isError"] and "display" in r["error"], r)
r = call("view", views=["sideways"])
check("view: unknown view rejected", r["_isError"] and "three_quarter" in r["error"], r)

r = call("scene_create", path="res://room3d.tscn", root_type="Node3D", overwrite=True)
t = call("scene_tree")
check("scene_create overwrite of the open scene shows the new, empty scene", not r["_isError"] and not t["tree"].get("children"), [r, t])

# The one changeset rule the tools cannot drive: a developer edit in between.
open(os.path.join(PROJ, "changeset_probe.go"), "w").write("go")
res_path = os.path.join(PROJ, "changeset_probe.txt")
for _ in range(100):
    if os.path.exists(res_path):
        break
    time.sleep(0.1)
probe = open(res_path).read() if os.path.exists(res_path) else "(no result)"
check("changeset refuses to roll back over a developer edit (editor probe)", probe.startswith("PASS"), probe)

print(f"\n{passed} passed, {len(failed)} failed")
if failed:
    print("FAILED:", *failed, sep="\n  ")
    sys.exit(1)
