"""Stress for the Current AI server, against a running editor. Run nightly:
    GODOT=... ai/tests/run_e2e.sh tests/stress.py
Fails when the server stops answering, slows down past the limits, or lets a client
that has not shown the token make the editor hold memory.
Reads .godot/editor/current_ai_connection.json in the project given as argv[1]."""
import json, os, socket, sys, threading, time, urllib.error, urllib.request

P = sys.argv[1]
CONN = json.load(open(os.path.join(P, ".godot/editor/current_ai_connection.json")))
URL, TOKEN = CONN["url"], CONN["token"]
PORT = int(URL.rsplit(":", 1)[1].split("/")[0])
failures = 0


def check(name, ok, detail=""):
    global failures
    print(("  ok   " if ok else "  FAIL ") + name + (f"  ({detail})" if detail != "" else ""))
    failures += 0 if ok else 1


def editor_rss_mb():
    """Resident memory of the editor process that serves PORT (Linux only; None elsewhere)."""
    try:
        for pid in os.listdir("/proc"):
            if pid.isdigit():
                cmd = open(f"/proc/{pid}/cmdline", "rb").read().split(b"\0")
                if b"--editor" in cmd and P.encode() in b" ".join(cmd) and not cmd[0].endswith(b"timeout"):
                    return int(open(f"/proc/{pid}/status").read().split("VmRSS:")[1].split()[0]) // 1024
    except OSError:
        pass
    return None


def rpc(method, token=TOKEN, timeout=30):
    h = {"Content-Type": "application/json", "Accept": "application/json, text/event-stream"}
    if token:
        h["Authorization"] = "Bearer " + token
    body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": {}}).encode()
    try:
        with urllib.request.urlopen(urllib.request.Request(URL, body, h, method="POST"), timeout=timeout) as r:
            return r.status
    except urllib.error.HTTPError as e:
        return e.code
    except Exception as e:  # noqa: BLE001 - any transport failure is a result here
        return repr(e)[:60]


def ping_ms():
    t = time.time()
    s = rpc("ping", timeout=20)
    return s, (time.time() - t) * 1000


print("Current AI server stress")
# 1. latency
lat = []
for _ in range(500):
    t = time.time()
    s = rpc("ping")
    lat.append((time.time() - t) * 1000)
    if s != 200:
        break
lat.sort()
check("500 sequential pings answered", len(lat) == 500 and s == 200, s)
check("ping p99 under 100 ms", lat[int(len(lat) * 0.99) - 1] < 100, f"p50 {lat[len(lat) // 2]:.1f} ms, p99 {lat[int(len(lat) * 0.99) - 1]:.1f} ms")

# 2. parallel clients (Godot's listen backlog is small: a refused connect is retried, as clients do)
res, lock = [], threading.Lock()
def worker():
    for i in range(40):
        for attempt in range(3):
            s = rpc("tools/list" if i % 2 else "ping")
            if s == 200:
                break
            time.sleep(0.05 * (attempt + 1))
        with lock:
            res.append(s)
ts = [threading.Thread(target=worker) for _ in range(16)]
t0 = time.time()
[t.start() for t in ts]
[t.join() for t in ts]
bad = [r for r in res if r != 200]
check("16 clients x 40 requests all answered", not bad, f"{len(res)} in {time.time() - t0:.1f}s, failed {bad[:3]}")

# 3. idle sockets that never send headers: the server keeps answering
socks = []
for _ in range(500):
    try:
        k = socket.create_connection(("127.0.0.1", PORT), timeout=5)
        k.send(b"POST / HTTP/1.1\r\nHost: 127.0.0.1\r\n")
        socks.append(k)
    except OSError:
        break
s, ms = ping_ms()
check("500 half-open connections: ping still answered", s == 200 and ms < 2000, f"{s}, {ms:.0f} ms")
for k in socks:
    k.close()

# 4. no token, huge bodies: refused from the headers, memory unchanged
r0 = editor_rss_mb()
refused = 0
for _ in range(40):
    k = socket.create_connection(("127.0.0.1", PORT), timeout=5)
    k.settimeout(5)
    try:
        k.sendall(b"POST / HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: 8000000\r\n\r\n" + b"x" * 1_000_000)
    except OSError:
        pass  # the server may close before the client finishes sending: that is the point
    try:
        refused += k.recv(32).startswith(b"HTTP/1.1 401")
    except OSError:
        pass
    k.close()
time.sleep(1)
r1 = editor_rss_mb()
check("40 unauthenticated 8 MB uploads refused with 401", refused == 40, refused)
if r0 is not None and r1 is not None:
    check("editor memory unchanged by them (under 64 MB growth)", r1 - r0 < 64, f"{r0} -> {r1} MB")

# 5. garbage
slow, answered = 0.0, 0
for i in range(200):
    k = socket.create_connection(("127.0.0.1", PORT), timeout=5)
    k.settimeout(5)
    t = time.time()
    try:
        k.sendall(os.urandom(100 + i) + b"\r\n\r\n")
        answered += k.recv(16).startswith(b"HTTP/1.1 4")
    except OSError:
        pass
    slow = max(slow, time.time() - t)
    k.close()
check("200 garbage requests each answered with a 4xx", answered == 200, answered)
check("and within 1 s", slow < 1.0, f"slowest {slow * 1000:.0f} ms")

# 6. wrong tokens
wrong = sum(1 for _ in range(100) if rpc("ping", token="x" * len(TOKEN)) != 401)
check("100 wrong tokens all refused", wrong == 0, wrong)
s, ms = ping_ms()
check("server healthy at the end", s == 200, f"{s}, {ms:.0f} ms")

print(f"\n{'STRESS OK' if failures == 0 else 'STRESS FAILED'} ({failures} failed)")
sys.exit(1 if failures else 0)
