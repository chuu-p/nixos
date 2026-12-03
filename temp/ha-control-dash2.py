import json, socket, base64, os

def ws_connect(host, port, path="/api/websocket"):
    key = base64.b64encode(os.urandom(16)).decode()
    s = socket.create_connection((host, port), timeout=30)
    req = (f"GET {path} HTTP/1.1\r\nHost: {host}:{port}\r\nUpgrade: websocket\r\n"
           f"Connection: Upgrade\r\nSec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n")
    s.sendall(req.encode())
    buf = b""
    while b"\r\n\r\n" not in buf:
        buf += s.recv(4096)
    head, rest = buf.split(b"\r\n\r\n", 1)
    state = {"rest": rest}

    def read(n):
        d = state["rest"]
        while len(d) < n:
            chunk = s.recv(65536)
            if not chunk:
                raise RuntimeError("connection closed")
            d += chunk
        state["rest"] = d[n:]
        return d[:n]

    def recv_msg():
        b1, b2 = read(2)
        op = b1 & 0x0F
        ln = b2 & 0x7F
        if ln == 126:
            ln = int.from_bytes(read(2), "big")
        elif ln == 127:
            ln = int.from_bytes(read(8), "big")
        if op == 8:
            raise RuntimeError("closed by server")
        return json.loads(read(ln).decode())

    def send_frame(obj):
        payload = json.dumps(obj).encode()
        header = b"\x81"
        n = len(payload)
        if n < 126:
            header += bytes([n])
        elif n < 65536:
            header += bytes([126]) + n.to_bytes(2, "big")
        else:
            header += bytes([127]) + n.to_bytes(8, "big")
        s.sendall(header + payload)

    return send_frame, recv_msg

tok = open("/root/hass-api-token.txt").read().strip()
send, recv = ws_connect("127.0.0.1", 8123)
hello = recv()
assert hello["type"] == "auth_required"
send({"type": "auth", "access_token": tok})
assert recv()["type"] == "auth_ok"

def msg(i, t, extra=None):
    o = {"id": i, "type": t}
    if extra:
        o.update(extra)
    send(o)
    while True:
        r = recv()
        if r.get("id") == i:
            return r

cams = [
    ("Chuck (192.168.178.122)", "tapo_200_chuck", "camera.tapo_200_chuck_hd_stream"),
    ("Blair (192.168.178.123)", "tapo_c200_blair", "camera.tapo_c200_blair_hd_stream"),
    ("Eric (192.168.178.124)", "tapo_c200_eric", "camera.tapo_c200_eric_hd_stream"),
]

def ptz_row(prefix):
    return {"type": "horizontal-stack", "cards": [
        {"type": "button", "entity": f"button.{prefix}_move_up", "name": "Up", "show_name": True,
         "grid_options": {"columns": 3, "rows": 1}},
        {"type": "button", "entity": f"button.{prefix}_move_left", "name": "Left", "show_name": True,
         "grid_options": {"columns": 3, "rows": 1}},
        {"type": "button", "entity": f"button.{prefix}_move_right", "name": "Right", "show_name": True,
         "grid_options": {"columns": 3, "rows": 1}},
        {"type": "button", "entity": f"button.{prefix}_move_down", "name": "Down", "show_name": True,
         "grid_options": {"columns": 3, "rows": 1}},
    ], "grid_options": {"columns": "full", "rows": "auto"}}

sections = []
for title, prefix, cam in cams:
    sections.append({
        "type": "grid",
        "cards": [
            {"type": "heading", "heading": title,
             "entities": [{"entity": f"switch.{prefix}_privacy"}, {"entity": f"switch.{prefix}_indicator_led"}]},
            {"type": "picture-entity", "entity": cam, "camera_view": "auto", "show_name": False,
             "grid_options": {"columns": "full", "rows": "auto"}},
            ptz_row(prefix),
            {"type": "entities",
             "entities": [
                 {"entity": f"select.{prefix}_motion_detection", "name": "Motion detection"},
                 {"entity": f"select.{prefix}_person_detection", "name": "Person detection"},
                 {"entity": f"select.{prefix}_night_vision", "name": "Night vision"},
                 {"entity": f"number.{prefix}_siren_volume", "name": "Siren volume"},
                 {"entity": f"media_player.{prefix}_speaker", "name": "Two-way audio"},
                 {"entity": f"sensor.{prefix}_rssi", "name": "Wi-Fi signal"},
             ],
             "grid_options": {"columns": "full", "rows": "auto"}},
        ],
    })

views = [
    {
        "title": "All cameras", "path": "all", "type": "sections", "max_columns": 1,
        "sections": [{
            "type": "grid",
            "cards": [
                {"type": "picture-entity", "entity": c, "camera_view": "auto", "show_name": True,
                 "grid_options": {"columns": "full", "rows": "auto"}}
                for c in ["camera.192_168_178_122", "camera.192_168_178_123", "camera.192_168_178_124"]
            ],
        }],
    },
    {
        "title": "Control", "path": "control", "type": "sections", "max_columns": 2,
        "sections": sections,
    },
]

r = msg(810, "lovelace/config/save", {"url_path": "cameras", "config": {"title": "Cameras", "views": views}})
print("save:", r.get("success"), r.get("error", ""))
r = msg(811, "lovelace/config", {"url_path": "cameras"})
print("views:", [(v.get("title"), v.get("path")) for v in (r.get("result") or {}).get("views", [])])
