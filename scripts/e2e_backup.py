"""Copies a library with `nenapu backup` while photos keep arriving, starts
a server on the copy, and compares every file. With an older server it also
checks that updating keeps everything.

    python3 scripts/e2e_backup.py path/to/nenapu [path/to/an/older/nenapu]

Uses made-up files only.
"""

import hashlib, json, os, re, shutil, subprocess, sys, tempfile, threading, time, urllib.error, urllib.request

server = os.path.abspath(sys.argv[1])
older = os.path.abspath(sys.argv[2]) if len(sys.argv) > 2 else server
work = tempfile.mkdtemp(prefix="nenapu-backup-")
base = "http://127.0.0.1:8096"
os.environ["no_proxy"] = "127.0.0.1"
failed = 0


def expect(what, got, want):
    global failed
    ok = want(got) if callable(want) else got == want
    failed += not ok
    print(("ok    " if ok else "WRONG ") + what + ("" if ok else f": {got!r}"))


def ask(method, path, body=None, token="", kind="application/json"):
    request = urllib.request.Request(f"{base}/api/{path}", body, {"Content-Type": kind, "Authorization": token}, method=method)
    with urllib.request.urlopen(request) as answer:
        return answer.read()


def call(method, path, body=None, token=""):
    return json.loads(ask(method, path, json.dumps(body).encode() if body is not None else None, token) or b"{}")


def start(program, data):
    log = open(f"{work}/log", "w+")
    process = subprocess.Popen([program, "serve", "--http", "127.0.0.1:8096", "--dir", data], stdout=log, stderr=log)
    for _ in range(100):
        time.sleep(0.1)
        try:
            call("GET", "health")
            break
        except OSError:
            pass
    log.seek(0)
    return process, log.read()


def stop(process):
    process.terminate()
    process.wait()


def send(content):
    form = b""
    for name, value in {"owner": user, "sha256": hashlib.sha256(content).hexdigest(), "kind": "photo"}.items():
        form += f'--b\r\nContent-Disposition: form-data; name="{name}"\r\n\r\n{value}\r\n'.encode()
    form += b'--b\r\nContent-Disposition: form-data; name="original"; filename="p.jpg"\r\n\r\n' + content + b"\r\n--b--\r\n"
    return json.loads(ask("POST", "collections/assets/records", form, token, "multipart/form-data; boundary=b"))["id"]


def library():
    """The id and fingerprint of every photo, from the files themselves."""
    session = call("POST", "collections/users/auth-with-password", {"identity": "a@example.com", "password": "test-pass-123"})
    key = session["token"]
    link = call("POST", "files/token", token=key)["token"]
    found, page = {}, 1
    while True:
        items = call("GET", f"collections/assets/records?perPage=200&page={page}", token=key)["items"]
        for item in items:
            content = ask("GET", f"files/assets/{item['id']}/{item['original']}?token={link}")
            found[item["id"]] = (hashlib.sha256(content).hexdigest(), item["favorite"])
        if len(items) < 200:
            return found
        page += 1


data, copy, restored = f"{work}/pb_data", f"{work}/copy", f"{work}/restored"
process = None
try:
    process, log = start(older, data)
    code = re.search(r"code=([A-Z0-9-]+)", log).group(1)
    session = call("POST", "nenapu/setup", {"code": code, "server_name": "Home", "name": "A", "email": "a@example.com", "password": "test-pass-123"})
    token, user = session["token"], session["record"]["id"]
    for i in range(60):
        photo = send(os.urandom(200_000 + i))
        if i % 7 == 0:
            call("PATCH", f"collections/assets/records/{photo}", {"favorite": True}, token)
    before = library()
    stop(process)

    process, _ = start(server, data)
    if older != server:
        expect("updating keeps every photo and favorite", library(), before)
        stop(process)
        refused = subprocess.run([server, "backup", copy, "--dir", data], capture_output=True, text=True)
        expect("a copy can be made without a running server", refused.returncode, 0)
        process, _ = start(server, data)

    # Photos keep arriving and being deleted for good meanwhile.
    busy = threading.Event()

    def arrive():
        while not busy.is_set():
            gone = send(os.urandom(100_000))
            call("POST", "nenapu/trash", {"assets": [gone]}, token)
            call("POST", "nenapu/trash/delete", {"assets": [gone]}, token)
            send(os.urandom(100_000))

    thread = threading.Thread(target=arrive)
    thread.start()
    time.sleep(0.5)
    for _ in range(5):
        done = subprocess.run([server, "backup", copy, "--dir", data], capture_output=True, text=True)
        expect("copied while photos arrive", (done.returncode, "need a look" in done.stdout + done.stderr), (0, False))
    busy.set()
    thread.join()
    done = subprocess.run([server, "backup", copy, "--dir", data, "--check-all"], capture_output=True, text=True)
    print("      " + done.stdout.strip())
    now = library()
    stop(process)

    shutil.copytree(copy, restored)
    process, _ = start(server, restored)
    expect("a server on the restored copy has everything", library(), now)
    expect("with the photos from before", set(before) <= set(now), True)
finally:
    if process:
        stop(process)
    shutil.rmtree(work)
print("\nAll as expected." if not failed else f"\n{failed} wrong.")
sys.exit(bool(failed))
