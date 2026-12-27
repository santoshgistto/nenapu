"""Measures a server with a large made-up library.

    python3 scripts/measure_large.py path/to/nenapu [PHOTOS] [FACES]

Fills the database directly, without files, so it shows how fast lists,
people, search and memories are, not pictures. Default: 20,000 and 50,000.
"""

import base64, json, os, random, re, shutil, sqlite3, struct, subprocess, sys, tempfile, time, urllib.error, urllib.request
from datetime import datetime, timedelta

server = os.path.abspath(sys.argv[1])
photos = int(sys.argv[2]) if len(sys.argv) > 2 else 20_000
faces = int(sys.argv[3]) if len(sys.argv) > 3 else 50_000
work = tempfile.mkdtemp(prefix="nenapu-large-")
data = f"{work}/pb_data"
base = "http://127.0.0.1:8093"
os.environ["no_proxy"] = "127.0.0.1"
random.seed(1)


def call(method, path, body=None):
    request = urllib.request.Request(f"{base}/api/{path}", json.dumps(body).encode() if body is not None else None, {"Content-Type": "application/json", "Authorization": token}, method=method)
    with urllib.request.urlopen(request) as answer:
        return json.loads(answer.read() or b"{}")


def start():
    log = open(f"{work}/log", "w+")
    process = subprocess.Popen([server, "serve", "--http", "127.0.0.1:8093", "--dir", data], stdout=log, stderr=log)
    for _ in range(600):
        time.sleep(0.1)
        try:
            urllib.request.urlopen(f"{base}/api/health")
            break
        except OSError:
            pass
    log.seek(0)
    return process, log.read()


def vector(center, length, spread):
    v = [c + random.gauss(0, spread) for c in center]
    size = sum(x * x for x in v) ** 0.5
    return [x / size for x in v]


def encode(v):
    """As the apps send it."""
    return base64.b64encode(struct.pack(f"<{len(v)}f", *v)).decode()


token = ""
process = None
try:
    process, log = start()
    code = re.search(r"code=([A-Z0-9-]+)", log).group(1)
    session = call("POST", "nenapu/setup", {"code": code, "server_name": "Large", "name": "A", "email": "a@example.com", "password": "test-pass-123"})
    token, user = session["token"], session["record"]["id"]
    process.terminate()
    process.wait()

    db = sqlite3.connect(f"{data}/data.db")
    space = db.execute("SELECT id FROM spaces WHERE owner = ?", (user,)).fetchone()[0]
    now = datetime.now()
    stamp = now.strftime("%Y-%m-%d %H:%M:%S.000Z")
    alive = [f"a{i:014d}" for i in range(photos)]
    for i, photo in enumerate(alive):
        taken = (now - timedelta(minutes=i * 5_256_000 // photos)).strftime("%Y-%m-%d %H:%M:%S.000Z")
        db.execute("INSERT INTO assets (id, owner, sha256, kind, taken_at, taken_from, width, height, original, preview, index_state, face_state, bytes, created, updated, favorite, duration, lat, lon, trashed_at, earlier_sha256) VALUES (?,?,?,?,?,'camera',4000,3000,'o.jpg','p.jpg','done','done',3000000,?,?,?,0,0,0,'','')",
                   (photo, user, f"{i:064x}", "photo", taken, stamp, stamp, i % 50 == 0))
        db.execute("INSERT INTO space_assets (id, space, asset, added_by, created) VALUES (?,?,?,?,?)", (f"l{i:014d}", space, photo, user, stamp))
    people = max(1, faces // 250)
    model = "yunet-2026may+sface-2021dec-v1"
    centers = [vector([0] * 128, 128, 1) for _ in range(people)]
    for i in range(people):
        db.execute("INSERT INTO people (id, space, name, hidden, cover, created, updated) VALUES (?,?,?,0,'',?,?)", (f"p{i:014d}", space, f"Person {i}" if i < 40 else "", stamp, stamp))
    for i in range(faces):
        who = random.randrange(people)
        db.execute("INSERT INTO faces (id, asset, person, model_id, vector, box, pixels, score, created) VALUES (?,?,?,?,?,'[0.1,0.1,0.2,0.2]',200,0.9,?)",
                   (f"f{i:014d}", random.choice(alive), f"p{who:014d}", model, encode(vector(centers[who], 128, 0.05)), stamp))
    small = [encode(vector([0] * 768, 768, 1)) for _ in range(200)]
    for i, photo in enumerate(alive):
        db.execute("INSERT INTO embeddings (id, asset, model_id, vector, created) VALUES (?,?,'siglip2-base-p16-224-v1',?,?)", (f"e{i:014d}", photo, small[i % 200], stamp))
    db.commit()
    db.close()

    began = time.time()
    process, _ = start()
    print(f"{photos} photos, {faces} faces, {people} people\n\n{'starting':34}{time.time() - began:7.2f} s")
    today = now.strftime("%Y-%m-%d")
    trash = {"assets": alive[-500:]}
    steps = [
        ("the first page of photos", "GET", "collections/assets/records?perPage=200&sort=-taken_at,-id&skipTotal=1&filter=trashed_at%3D%22%22", None),
        ("months", "GET", "nenapu/timeline/months", None),
        ("favorites", "GET", "collections/assets/records?perPage=500&filter=favorite%3Dtrue", None),
        ("people", "GET", "nenapu/people?hidden=1", None),
        ("one person's photos", "GET", "nenapu/people/p00000000000000/assets?page=1", None),
        ("same person?", "GET", "nenapu/people/questions", None),
        ("search", "POST", "nenapu/search", {"model_id": "siglip2-base-p16-224-v1", "vector": small[0]}),
        ("memories", "GET", f"nenapu/memories?date={today}&offset=0", None),
        ("accounts", "GET", "nenapu/admin/users", None),
        ("500 to the trash", "POST", "nenapu/trash", trash),
        ("500 deleted for good", "POST", "nenapu/trash/delete", trash),
    ]
    for name, method, path, body in steps:
        times = []
        for _ in range(1 if method == "POST" and "trash" in path else 2):
            began = time.time()
            try:
                call(method, path, body)
            except urllib.error.HTTPError as e:
                times.append(f"{e.code}")
                continue
            times.append(f"{time.time() - began:7.2f} s")
        print(f"{name:34}{'  then '.join(times)}")
    with open(f"/proc/{process.pid}/status") as f:
        print(f"{'memory':34}{int(re.search(r'VmRSS:\s+(\d+)', f.read()).group(1)) // 1024:7} MB")
finally:
    if process:
        process.terminate()
        process.wait()
    shutil.rmtree(work)
