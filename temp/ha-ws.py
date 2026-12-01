import json, socket, base64, os, struct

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
            raise RuntimeError("closed by server: " + read(ln).decode(errors="replace"))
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

rt = open("/root/hass-access-token.txt").read().strip()
send, recv = ws_connect("127.0.0.1", 8123)
hello = recv()
assert hello["type"] == "auth_required", hello
send({"type": "auth", "access_token": rt})
r = recv()
print("ws auth:", r["type"])
if r["type"] != "auth_ok":
    print(json.dumps(r)[:300])
    raise SystemExit(1)
send({"id": 2, "type": "auth/long_lived_access_token", "client_name": "iroh-agent", "lifespan": 3652})
r2 = recv()
assert r2["type"] == "result" and r2["success"], r2
open("/root/hass-api-token.txt", "w").write(r2["result"])
print("long-lived token created, len:", len(r2["result"]))
