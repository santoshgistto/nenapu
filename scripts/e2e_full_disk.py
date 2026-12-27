"""Fills the disk of a real server and checks that nothing is lost.

    sudo python3 scripts/e2e_full_disk.py path/to/nenapu

Needs root, to make a small disk in memory. Uses made-up files only.
"""

import hashlib, json, os, re, sqlite3, subprocess, sys, tempfile, time, urllib.error, urllib.request

server = os.path.abspath(sys.argv[1])
disk = tempfile.mkdtemp(prefix="nenapu-disk-")
data = f"{disk}/pb_data"
base = "http://127.0.0.1:8097"
os.environ["no_proxy"] = "127.0.0.1"
failed = 0


def expect(what, got, want):
    global failed
    ok = want(got) if callable(want) else got == want
    failed += not ok
    print(("ok    " if ok else "WRONG ") + what + ("" if ok else f": {got!r}"))


def call(method, path, body=None, token="", kind="application/json"):
    request = urllib.request.Request(f"{base}/api/{path}", body, {"Content-Type": kind, "Authorization": token}, method=method)
    try:
        with urllib.request.urlopen(request) as answer:
            return answer.status, json.loads(answer.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")


def start():
    log = open(f"{disk}.log", "w+")
    process = subprocess.Popen([server, "serve", "--http", "127.0.0.1:8097", "--dir", data], stdout=log, stderr=log)
    for _ in range(100):
        time.sleep(0.1)
        try:
            if call("GET", "health")[0] == 200:
                break
        except OSError:
            pass
    log.seek(0)
    return process, log.read()


def send(content):
    form = b""
    for name, value in {"owner": user, "sha256": hashlib.sha256(content).hexdigest(), "kind": "video"}.items():
        form += f'--b\r\nContent-Disposition: form-data; name="{name}"\r\n\r\n{value}\r\n'.encode()
    form += b'--b\r\nContent-Disposition: form-data; name="original"; filename="v.mp4"\r\n\r\n' + content + b"\r\n--b--\r\n"
    return call("POST", "collections/assets/records", form, token, "multipart/form-data; boundary=b")[0]


def whole():
    """Every stored file has the fingerprint it was sent with."""
    db = sqlite3.connect(f"{data}/data.db")
    if db.execute("PRAGMA integrity_check").fetchone()[0] != "ok":
        return "the database is damaged"
    rows = db.execute("SELECT a.id, a.original, a.sha256, c.id FROM assets a, _collections c WHERE c.name = 'assets'").fetchall()
    for photo, name, sha, collection in rows:
        with open(f"{data}/storage/{collection}/{photo}/{name}", "rb") as f:
            if hashlib.sha256(f.read()).hexdigest() != sha:
                return f"{photo} is damaged"
    return len(rows)


subprocess.run(["mount", "-t", "tmpfs", "-o", "size=700m", "tmpfs", disk], check=True)
process = None
try:
    process, log = start()
    code = re.search(r"code=([A-Z0-9-]+)", log).group(1)
    _, session = call("POST", "nenapu/setup", json.dumps({
        "code": code, "server_name": "Small", "name": "A", "email": "a@example.com", "password": "test-pass-123"}).encode())
    token, user = session["token"], session["record"]["id"]

    sent = []
    while (status := send(os.urandom(20 << 20))) == 200 and len(sent) < 50:
        sent.append(status)
    expect("the server takes files until the reserve is reached", len(sent), lambda n: 5 <= n <= 11)
    expect("then it says that there is no room", status, 507)
    _, asked = call("GET", "nenapu/assets/exists?sha256=" + "0" * 64, token=token)
    expect("a phone that asks is told so", asked["largest"], lambda n: n < 20 << 20)
    expect("what does not change the disk much still works", send(b"small" * 1000), 200)
    expect("nothing is left of the refused one", os.listdir(f"{data}/.nenapu_arriving"), [])
    expect("everything stored is whole", whole(), len(sent) + 1)

    # Something else on the machine takes the reserve as well.
    with open(f"{disk}/other", "wb") as other:
        try:
            while True:
                other.write(bytes(1 << 20))
                other.flush()
        except OSError:
            pass
    expect("with no room at all, a file is not stored", send(os.urandom(900_000)), lambda s: s >= 400)
    expect("the server is still there", call("GET", "health")[0], 200)
    expect("photos can still be listed", call("GET", "collections/assets/records", token=token)[1].get("totalItems"), len(sent) + 1)

    process.kill()
    process.wait()
    process, _ = start()
    expect("it starts again on a full disk", process.poll(), None)
    os.remove(f"{disk}/other")
    expect("with room again, files are stored again", send(b"again" * 1000), 200)
    expect("everything stored is whole", whole(), len(sent) + 2)
finally:
    if process:
        process.terminate()
        process.wait()
    subprocess.run(["umount", "-l", disk])
print("\nAll as expected." if not failed else f"\n{failed} wrong.")
sys.exit(bool(failed))
