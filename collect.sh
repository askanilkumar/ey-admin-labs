#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# collect.sh — pull every participant's progress file into Cloud Shell.
#
#   ./collect.sh            # today's day (5 Dec=1, 6 Dec=2, 12 Dec=3), VMs hgenai01..hgenai30
#   DAY=2 ./collect.sh      # force a day
#   ./collect.sh hgenai31   # one VM (test on your own first)
#
# On each VM it runs  python sync.py  (merges Quest downloads + lab results),
# then copies progress/dayN.json back. Output:
#   collected/dayN/hgenaiNN.json  +  collected/class_dayN.json  (load this in the dashboard)
# and prints a leaderboard in the terminal.
# Then it publishes a FIRST-NAMES-ONLY copy to GitHub (branch "data" of
# EY_GENAI_DEC26) so the dashboard link loads it by itself for everyone.
# Needs a GitHub token in ~/secrets/gh_token (see README). No token = no publish
# (the manual 📂 Load class file still works with collected/class_dayN.json).
# ─────────────────────────────────────────────────────────────────────────────
set -u
RG=${RG:-rg-hindalco-genai}
if [ -z "${DAY:-}" ]; then
  case $(TZ=Asia/Kolkata date +%F) in 2026-12-06) DAY=2;; 2026-12-12) DAY=3;; *) DAY=1;; esac
fi
PAR=${PAR:-8}
VMS=("$@"); [ ${#VMS[@]} -eq 0 ] && VMS=($(seq -f "hgenai%02g" 1 30))
OUT=collected/day$DAY; mkdir -p "$OUT"; rm -f "$OUT"/*.raw

REMOTE=$(cat <<REMOTE_SCRIPT
D=/home/azureuser/labs/EY_GENAI_DEC26
PY=/opt/lab/bin/python; [ -x \$PY ] || PY=python3
cd \$D && sudo -u azureuser -H \$PY sync.py --quiet --day $DAY >/dev/null 2>&1
F=\$D/progress/day$DAY.json
if [ -f \$F ]; then echo BEGIN; gzip -c \$F | base64 -w0; echo; echo END; else echo NOFILE; fi
REMOTE_SCRIPT
)

grab_one() {
  az vm run-command invoke -g "$RG" -n "$1" --command-id RunShellScript \
     --scripts "$REMOTE" --query "value[0].message" -o tsv > "$OUT/$1.raw" 2>&1
}
export -f grab_one; export RG REMOTE OUT
echo "Collecting Day $DAY from ${#VMS[@]} VM(s) ... (about 2–3 min for all)"
printf "%s\n" "${VMS[@]}" | xargs -P "$PAR" -I{} bash -c 'grab_one {}'

python3 - "$OUT" "$DAY" <<'PY'
import base64, glob, gzip, json, os, sys
from datetime import datetime, timezone
out, day = sys.argv[1], int(sys.argv[2])
people, off, nofile = [], [], []
for raw in sorted(glob.glob(f"{out}/*.raw")):
    vm = os.path.basename(raw)[:-4]
    txt = open(raw).read()
    if "BEGIN" in txt and "END" in txt:
        b64 = txt.split("BEGIN", 1)[1].split("END", 1)[0].strip()
        try:
            d = json.loads(gzip.decompress(base64.b64decode(b64)))
            d["config_id"], d["student_id"] = d.get("student_id"), vm  # the VM is the source of truth
            json.dump(d, open(f"{out}/{vm}.json", "w"))
            people.append(d)
        except Exception:
            nofile.append(vm)
    elif "NOFILE" in txt:
        nofile.append(vm)
    else:
        off.append(vm)
now = datetime.now(timezone.utc).astimezone().isoformat(timespec="seconds")
json.dump({"day": day, "collected_at": now, "people": people, "unreachable": off, "no_file": nofile},
          open(f"collected/class_day{day}.json", "w"))
LV = ["L0", "L1", "L2", "L3", "L4", "L5"] + (["L6"] if day == 2 else []) + (["L6", "L7"] if day == 3 else [])
def row(p):
    labs = p.get("labs", {})
    cells = "".join("★" if labs.get(k, {}).get("stretch_pass") else "●" if labs.get(k, {}).get("basic_pass")
                    else "✖" if k in labs else "·" for k in LV)
    return p.get("xp", 0), p["student_id"], (p.get("student_name") or "")[:22], cells
rows = sorted((row(p) for p in people), reverse=True)
print(f"\n{'#':>3}  {'VM':<9} {'Name':<23} {'L0-' + LV[-1]:<7} {'XP':>5}")
for i, (xp, vm, name, cells) in enumerate(rows, 1):
    print(f"{i:>3}  {vm:<9} {name:<23} {cells:<7} {xp:>5}")
print("\n● basic  ★ stretch  ✖ tried, failing  · not started")
print(f"Collected {len(people)} · no progress yet: {' '.join(nofile) or '-'} · VM off/unreachable: {' '.join(off) or '-'}")
print(f"Dashboard file: collected/class_day{day}.json")

# ── publish a first-names-only copy for the dashboard (branch "data") ──
import urllib.request, urllib.error
tok = os.environ.get("GH_TOKEN", "").strip()
tf = os.path.expanduser("~/secrets/gh_token")
if not tok and os.path.exists(tf):
    tok = open(tf).read().strip()
if not tok:
    print("\n⚠️  Not published (no token in ~/secrets/gh_token). Dashboard: use 📂 Load class file.")
    sys.exit(0)
pub = []
for p in people:
    q = {k: v for k, v in p.items() if k != "config_id"}
    q["student_name"] = ((p.get("student_name") or p["student_id"]).split() or [p["student_id"]])[0][:20]
    pub.append(q)
body = json.dumps({"day": day, "collected_at": now, "people": pub, "unreachable": off, "no_file": nofile})
API = "https://api.github.com/repos/" + os.environ.get("REPO", "askanilkumar/EY_GENAI_DEC26")
def gh(method, path, data=None):
    req = urllib.request.Request(API + path, method=method, data=json.dumps(data).encode() if data else None,
        headers={"Authorization": "Bearer " + tok, "Accept": "application/vnd.github+json", "User-Agent": "ey-collect"})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, {}
try:
    st, _ = gh("GET", "/git/ref/heads/data")
    if st == 404:                       # first time: make the "data" branch from main
        st, m = gh("GET", "/git/ref/heads/main")
        gh("POST", "/git/refs", {"ref": "refs/heads/data", "sha": m["object"]["sha"]})
    path = f"/contents/class_day{day}.json"
    st, old = gh("GET", path + "?ref=data")
    put = {"message": f"class day {day} {now}", "branch": "data",
           "content": base64.b64encode(body.encode()).decode()}
    if st == 200:
        put["sha"] = old["sha"]
    st, _ = gh("PUT", path, put)
    if st in (200, 201):
        print(f"\n✅ Published to the dashboard (first names only). Open: https://askanilkumar.github.io/EY_GENAI_DEC26/dashboard/")
    elif st in (401, 403):
        print(f"\n❌ Publish refused ({st}): token wrong/expired or no 'Contents: write' on EY_GENAI_DEC26. Use 📂 Load class file.")
    else:
        print(f"\n❌ Publish failed (HTTP {st}). Use 📂 Load class file.")
except Exception as e:
    print(f"\n❌ Publish failed ({e}). Use 📂 Load class file.")
PY
