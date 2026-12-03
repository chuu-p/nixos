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

msgid = 300
def msg(obj):
    global msgid
    msgid += 1
    obj["id"] = msgid
    send(obj)
    while True:
        r = recv()
        if r.get("id") == msgid:
            return r

cams = ["camera.192_168_178_122", "camera.192_168_178_123", "camera.192_168_178_124"]
r = msg({"type": "lovelace/config/save", "config": {
    "title": "Home",
    "views": [{
        "title": "Cameras",
        "path": "overview",
        "cards": [
            {"type": "picture-entity", "entity": c, "camera_view": "live", "show_name": True}
            for c in cams
        ],
    }],
}})
print("save:", r.get("success"), r.get("error", ""))
r = msg({"type": "lovelace/config"})
res = r.get("result") or {}
print("views now:", [(v.get("title"), v.get("path")) for v in res.get("views", [])])
