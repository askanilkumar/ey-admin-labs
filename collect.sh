#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# collect.sh — pull every participant's progress file into Cloud Shell.
#
#   ./collect.sh            # Day 1, participant VMs hgenai01..hgenai30
#   DAY=2 ./collect.sh
#   ./collect.sh hgenai31   # one VM (test on your own first)
#
# On each VM it runs  python sync.py  (merges Quest downloads + lab results),
# then copies progress/dayN.json back. Output:
#   collected/dayN/hgenaiNN.json  +  collected/class_dayN.json  (load this in the dashboard)
# and prints a leaderboard in the terminal.
# Cloud Shell → Manage files → Download → collected/class_dayN.json
# ─────────────────────────────────────────────────────────────────────────────
set -u
RG=${RG:-rg-hindalco-genai}
DAY=${DAY:-1}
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
LV = ["L0", "L1", "L2", "L3", "L4", "L5"]
def row(p):
    labs = p.get("labs", {})
    cells = "".join("★" if labs.get(k, {}).get("stretch_pass") else "●" if labs.get(k, {}).get("basic_pass")
                    else "✖" if k in labs else "·" for k in LV)
    return p.get("xp", 0), p["student_id"], (p.get("student_name") or "")[:22], cells
rows = sorted((row(p) for p in people), reverse=True)
print(f"\n{'#':>3}  {'VM':<9} {'Name':<23} {'L0-L5':<7} {'XP':>5}")
for i, (xp, vm, name, cells) in enumerate(rows, 1):
    print(f"{i:>3}  {vm:<9} {name:<23} {cells:<7} {xp:>5}")
print("\n● basic  ★ stretch  ✖ tried, failing  · not started")
print(f"Collected {len(people)} · no progress yet: {' '.join(nofile) or '-'} · VM off/unreachable: {' '.join(off) or '-'}")
print(f"Dashboard file: collected/class_day{day}.json")
PY
