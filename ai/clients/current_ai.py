#!/usr/bin/env python3
"""Tiny Current AI MCP client: a library and a CLI.

Library:
    from current_ai import CurrentAI
    ai = CurrentAI("/path/to/project")     # reads .godot/editor/current_ai_connection.json
    ai.call("edit", ops=[...])              # raises CurrentAIError on tool errors
    ai.try_call("status")                   # returns the dict, never raises on tool errors

CLI:
    current_ai.py [--project DIR] TOOL [JSON-ARGS]
    current_ai.py status
    current_ai.py api '{"class": "CharacterBody2D"}'
    current_ai.py --png shot.png game '{"action": "screenshot"}'
"""
import base64, json, os, sys, urllib.request, urllib.error


class CurrentAIError(Exception):
    def __init__(self, tool, result):
        super().__init__(f"{tool}: {result.get('error')}")
        self.tool, self.result = tool, result


class CurrentAI:
    def __init__(self, project=".", url=None, token=None):
        if url is None or token is None:
            conn_path = os.path.join(project, ".godot", "editor", "current_ai_connection.json")
            with open(conn_path) as f:
                conn = json.load(f)
            url, token = url or conn["url"], token or conn["token"]
        self.url, self.token, self._id = url, token, 0
        self.last_images = []
        self._rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {},
                                 "clientInfo": {"name": "current_ai.py", "version": "0.1"}})

    def _rpc(self, method, params):
        self._id += 1
        body = json.dumps({"jsonrpc": "2.0", "id": self._id, "method": method, "params": params}).encode()
        req = urllib.request.Request(self.url, data=body, method="POST", headers={
            "Content-Type": "application/json", "Accept": "application/json, text/event-stream",
            "Authorization": "Bearer " + self.token})
        try:
            with urllib.request.urlopen(req, timeout=180) as r:
                msg = json.loads(r.read())
        except urllib.error.HTTPError as e:
            raise RuntimeError(f"HTTP {e.code}: {e.read().decode(errors='replace')}") from None
        if "error" in msg:
            raise RuntimeError(f"JSON-RPC error: {msg['error']}")
        return msg["result"]

    def tools(self):
        return self._rpc("tools/list", {})["tools"]

    def try_call(self, tool, **args):
        res = self._rpc("tools/call", {"name": tool, "arguments": args})
        data = json.loads(res["content"][0]["text"])
        self.last_images = [base64.b64decode(c["data"]) for c in res["content"] if c.get("type") == "image"]
        return data

    def call(self, tool, **args):
        data = self.try_call(tool, **args)
        if "error" in data:
            raise CurrentAIError(tool, data)
        return data


def main(argv):
    project, png = ".", None
    while argv and argv[0].startswith("--"):
        flag = argv.pop(0)
        if flag == "--project":
            project = argv.pop(0)
        elif flag == "--png":
            png = argv.pop(0)
    if not argv:
        print(__doc__)
        return 2
    ai = CurrentAI(project)
    tool = argv[0]
    args = json.loads(argv[1]) if len(argv) > 1 else {}
    if tool == "tools":
        for t in ai.tools():
            print(f"{t['name']:14} {t['description'][:100]}")
        return 0
    data = ai.try_call(tool, **args)
    print(json.dumps(data, indent=2))
    if png and ai.last_images:
        open(png, "wb").write(ai.last_images[0])
        print(f"(image saved to {png})", file=sys.stderr)
    return 1 if "error" in data else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
