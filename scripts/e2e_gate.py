"""Does to a real server what a stranger on the network could.

    python3 scripts/e2e_gate.py path/to/nenapu [--slow]

With --slow it also sends a file for longer than any other request may take
(six minutes).
"""

import hashlib, json, os, re, shutil, socket, subprocess, sys, tempfile, time, urllib.error, urllib.request

server, slow = os.path.abspath(sys.argv[1]), "--slow" in sys.argv
work = tempfile.mkdtemp(prefix="nenapu-gate-")
port = 8094
os.environ["no_proxy"] = "127.0.0.1"
failed = 0


def expect(what, got, want):
    global failed
    ok = want(got) if callable(want) else got == want
    failed += not ok
    print(("ok    " if ok else "WRONG ") + what + ("" if ok else f": {got!r}"))


def call(method, path, body=None, headers={}):
    request = urllib.request.Request(f"http://127.0.0.1:{port}/api/{path}", json.dumps(body).encode() if body else None, {"Content-Type": "application/json", **headers}, method=method)
    try:
        with urllib.request.urlopen(request) as answer:
            return answer.status, json.loads(answer.read() or b"{}"), answer.headers
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}"), e.headers


def memory():
    with open(f"/proc/{process.pid}/status") as f:
        return int(re.search(r"VmRSS:\s+(\d+)", f.read()).group(1)) // 1024


def raw(head, body=b""):
    s = socket.create_connection(("127.0.0.1", port))
    s.sendall(head.replace("\n", "\r\n").encode() + b"\r\n\r\n" + body)
    return s


log = open(f"{work}/log", "w+")
process = subprocess.Popen([server, "serve", "--http", f"127.0.0.1:{port}", "--dir", f"{work}/pb_data"], stdout=log, stderr=log)
try:
    time.sleep(2)
    log.seek(0)
    code = re.search(r"code=([A-Z0-9-]+)", log.read()).group(1)

    for _ in range(12):
        call("POST", "nenapu/setup", {"code": "AAAAAAAA"}, {"X-Forwarded-For": "1.2.3.4"})
    account = {"code": code, "server_name": "Home", "name": "A", "email": "a@example.com", "password": "test-pass-123"}
    status, session, headers = call("POST", "nenapu/setup", account)
    expect("a stranger who guesses does not keep the owner from setting up", status, 200)
    expect("other websites get no permission", headers.get("Access-Control-Allow-Origin"), None)
    token, user = session["token"], session["record"]["id"]

    sign_in = {"identity": "a@example.com", "password": "wrong-password"}
    answers = [call("POST", "collections/users/auth-with-password", sign_in, {"X-Forwarded-For": "1.2.3.4"})[0] for _ in range(12)]
    expect("guessing a password ends after ten", answers, [400] * 10 + [429] * 2)
    right = {**sign_in, "password": "test-pass-123"}
    expect("and not for the owner, from elsewhere", call("POST", "collections/users/auth-with-password", right, {"X-Forwarded-For": "5.6.7.8"})[0], 200)

    before = memory()
    s = raw(f"POST /api/collections/assets/records HTTP/1.1\nHost: x\nContent-Type: application/json\nTransfer-Encoding: chunked")
    try:
        for _ in range(300):
            s.sendall(b"100000\r\n" + b"a" * (1 << 20) + b"\r\n")
    except OSError:
        pass
    s.close()
    expect("a stranger's endless body takes no memory", memory() - before, lambda mb: mb < 60)
    arrived = f"{work}/pb_data/.nenapu_arriving"
    s = raw("POST /api/collections/assets/records HTTP/1.1\nHost: x\nContent-Type: multipart/form-data; boundary=b\nContent-Length: 9000000000")
    s.settimeout(5)
    expect("a stranger's file is refused at once", s.recv(12), b"HTTP/1.1 401")
    expect("and leaves nothing on the disk", os.listdir(arrived), [])

    held = [raw("POST /api/nenapu/setup HTTP/1.1\nHost: x\nContent-Type: application/json\nContent-Length: 1000", b"{") for _ in range(200)]
    time.sleep(35)
    still = 0
    for s in held:
        s.setblocking(False)
        try:
            while s.recv(4096):
                pass
        except BlockingIOError:
            still += 1
        except OSError:
            pass
    expect("connections that say nothing end after half a minute", still, 0)

    if slow:
        content = os.urandom(420_000)
        form = b""
        for name, value in {"owner": user, "sha256": hashlib.sha256(content).hexdigest(), "kind": "video"}.items():
            form += f'--b\r\nContent-Disposition: form-data; name="{name}"\r\n\r\n{value}\r\n'.encode()
        form += b'--b\r\nContent-Disposition: form-data; name="original"; filename="v.mp4"\r\n\r\n' + content + b"\r\n--b--\r\n"
        s = raw(f"POST /api/collections/assets/records HTTP/1.1\nHost: x\nAuthorization: {token}\nContent-Type: multipart/form-data; boundary=b\nContent-Length: {len(form)}")
        for i in range(0, len(form), 1100):
            s.sendall(form[i:i + 1100])
            time.sleep(1)
        expect("a slow file gets the time it needs", s.recv(12), b"HTTP/1.1 200")
finally:
    process.terminate()
    process.wait()
    shutil.rmtree(work)
print("\nAll as expected." if not failed else f"\n{failed} wrong.")
sys.exit(bool(failed))
