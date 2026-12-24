"""Pretend TVs on this computer, for trying the Play build on an emulator (which sees it as 10.0.2.2).

    python3 tvs.py android_tv|samsung|lg|roku <folder>

Everything the app does is added to <folder>/<brand>.log, and Android TV's pairing code is written
to <folder>/code. Written from the app's own side of each protocol, so this proves the shrunk build
still behaves like the normal one, not that a real TV agrees.
"""
import datetime, hashlib, http.server, json, os, ssl, sys, threading, time
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.x509.oid import NameOID

brand, out = sys.argv[1], sys.argv[2]
HOST = "0.0.0.0"
os.makedirs(out, exist_ok=True)
CERT, KEY = f"{out}/{brand}.pem", f"{out}/{brand}.key"


def log(*a):
    with open(f"{out}/{brand}.log", "a") as f:
        print(*a, file=f)


def make_cert():
    k = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    n = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "Pretend TV")])
    now = datetime.datetime.now(datetime.timezone.utc)
    c = (x509.CertificateBuilder().subject_name(n).issuer_name(n).public_key(k.public_key()).serial_number(1)
         .not_valid_before(now - datetime.timedelta(days=1)).not_valid_after(now + datetime.timedelta(days=30))
         .sign(k, hashes.SHA256()))
    open(CERT, "wb").write(c.public_bytes(serialization.Encoding.PEM))
    open(KEY, "wb").write(k.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()))
    return c


def http_server(port, answer):
    class H(http.server.BaseHTTPRequestHandler):
        def do(self):
            self.rfile.read(int(self.headers.get("Content-Length") or 0))
            body = answer(self.command, self.path)
            log("http", self.command, self.path)
            self.send_response(200 if body is not None else 404)
            self.send_header("Content-Length", str(len(body or "")))
            self.end_headers()
            self.wfile.write((body or "").encode())
        do_GET = do_POST = do
        def log_message(self, *a): pass
    s = http.server.ThreadingHTTPServer((HOST, port), H)
    threading.Thread(target=s.serve_forever, daemon=True).start()


def ws_server(port, handler, tls=True):
    from websockets.sync.server import serve
    ctx = None
    if tls:
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.load_cert_chain(CERT, KEY)
    s = serve(handler, HOST, port, ssl=ctx)
    threading.Thread(target=s.serve_forever, daemon=True).start()


# ------------------------------------------------------------------ Roku
def roku():
    info = ("<device-info><user-device-name>Pretend Roku</user-device-name><power-mode>PowerOn</power-mode>"
            "<wifi-mac>02:00:00:00:00:01</wifi-mac></device-info>")
    def answer(method, path):
        if method == "POST":
            log("key", path)
            return ""
        return {"/query/device-info": info, "/query/active-app": "<active-app><app>Roku</app></active-app>",
                "/query/apps": '<apps><app id="12" version="1.0">Demo App</app></apps>'}.get(path)
    http_server(8060, answer)


# --------------------------------------------------------------- Samsung
def samsung():
    make_cert()
    http_server(8001, lambda m, p: json.dumps({"device": {"name": "Pretend Samsung", "PowerState": "on"}}))
    def handler(ws):
        log("connect", "token" if "token=" in ws.request.path else "new")
        ws.send(json.dumps({"event": "ms.channel.connect", "data": {"token": "12345678"}}))
        for m in ws:
            p = json.loads(m).get("params", {})
            log("key", p.get("DataOfCmd") or p.get("event"))
    ws_server(8002, handler)


# -------------------------------------------------------------------- LG
def lg():
    make_cert()
    def handler(ws):
        if ws.request.path == "/pointer":
            for m in ws:
                log("key", " ".join(m.split()))
            return
        for m in ws:
            j = json.loads(m)
            if j.get("type") == "register":
                log("connect", "token" if j["payload"].get("client-key") else "new")
                ws.send(json.dumps({"type": "registered", "id": "register", "payload": {"client-key": "pretend"}}))
                continue
            uri = j.get("uri", "")
            p = {"returnValue": True}
            if "PointerInputSocket" in uri: p["socketPath"] = "wss://10.0.2.2:3001/pointer"
            if "getPowerState" in uri: p["state"] = "Active"
            if "getVolume" in uri: p["volumeStatus"] = {"volume": 12, "maxVolume": 100, "muteStatus": False}
            log("ask", uri)
            ws.send(json.dumps({"type": "response", "id": j.get("id"), "payload": p}))
    ws_server(3001, handler)
    ws_server(3000, handler, tls=False)


# ------------------------------------------------------------ Android TV
def vint(n):
    b = b""
    while n >= 0x80:
        b += bytes([n & 0x7F | 0x80]); n >>= 7
    return b + bytes([n])


def num(f, v): return vint(f << 3) + vint(v)
def sub(f, b): return vint(f << 3 | 2) + vint(len(b)) + b


def parse(b):
    m, i = {}, 0
    def v():
        nonlocal i
        r = s = 0
        while True:
            x = b[i]; i += 1
            r |= (x & 0x7F) << s; s += 7
            if not x & 0x80: return r
    while i < len(b):
        t = v()
        if t & 7 == 0: m[t >> 3] = v()
        else:
            n = v(); m[t >> 3] = b[i:i + n]; i += n
    return m


def android_tv():
    import socket
    from OpenSSL import SSL
    server = make_cert().public_key().public_numbers()

    def raw(n): return n.to_bytes((n.bit_length() + 7) // 8, "big")

    def listen(port, handle):
        ctx = SSL.Context(SSL.TLS_SERVER_METHOD)
        ctx.use_certificate_file(CERT); ctx.use_privatekey_file(KEY)
        # Like a TV: the phone must show a certificate, and any self-made one will do.
        ctx.set_verify(SSL.VERIFY_PEER | SSL.VERIFY_FAIL_IF_NO_PEER_CERT, lambda *a: True)
        s = socket.create_server((HOST, port))
        def one(c):
            t = SSL.Connection(ctx, c); t.set_accept_state()
            def read(n):
                b = b""
                while len(b) < n: b += t.recv(n - len(b))
                return b
            def get():
                n = s = 0
                while True:
                    x = read(1)[0]; n |= (x & 0x7F) << s; s += 7
                    if not x & 0x80: break
                return parse(read(n)) if n else {}
            try:
                t.do_handshake()
                handle(t, get, lambda b: t.sendall(vint(len(b)) + b))
            except (SSL.Error, OSError) as e:
                log("closed", port, type(e).__name__)  # also the app knocking on the port
        def loop():
            while True: threading.Thread(target=one, args=(s.accept()[0],), daemon=True).start()
        threading.Thread(target=loop, daemon=True).start()

    def pairing(t, get, send):
        ok = num(1, 2) + num(2, 200)
        for ask, reply in ((10, 11), (20, 20), (30, 31)):
            assert ask in get()
            send(ok + sub(reply, num(1, 1)))
        phone = t.get_peer_certificate().to_cryptography().public_key().public_numbers()
        nonce = os.urandom(2)
        secret = hashlib.sha256(raw(phone.n) + raw(phone.e) + raw(server.n) + raw(server.e) + nonce).digest()
        open(f"{out}/code", "w").write((secret[:1] + nonce).hex().upper())
        good = parse(get()[40])[1] == secret
        log("paired", good)
        send(ok + sub(41, sub(1, secret)) if good else num(1, 2) + num(2, 402))

    def remote(t, get, send):
        send(sub(1, num(1, 622)))
        log("connect", parse(parse(get()[1])[2])[5].decode())
        send(sub(2, num(1, 622))); get()
        send(sub(40, num(1, 1)))
        while True:
            m = get()
            if 10 in m: log("key", parse(m[10])[1])

    listen(6467, pairing); listen(6466, remote)


{"roku": roku, "samsung": samsung, "lg": lg, "android_tv": android_tv}[brand]()
log("ready")
while True: time.sleep(60)
