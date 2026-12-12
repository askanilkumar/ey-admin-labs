#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# day3-start.sh — Day 3 morning in ONE command (run in Cloud Shell, inside ~/ey-admin-labs)
#
#   ./day3-start.sh hgenai31        test first on your own VM
#   ./day3-start.sh                 all participants who came on Day 2 + hgenai31
#   ./day3-start.sh hgenai05        a late joiner (absent on Day 2): start + EY setting + files
#
# Steps: 1) start the VMs  2) put the EY web setting back on hgenai01-22 (they were
# switched to Hindalco's port 8501 on 9 Dec)  3) push the Day 3 files from GitHub  4) check the lab URLs.
# Safe to run again: starting a running VM, restoring the setting and pushing are all repeatable.
# ─────────────────────────────────────────────────────────────────────────────
set -u
RG=${RG:-rg-hindalco-genai}
ABSENT="02 05 08 09 10 11 14 15 16 22"          # did not come on Day 1/2 — kept stopped

if [ $# -gt 0 ]; then
  VMS=("$@")
else
  VMS=()
  for i in $(seq -w 1 31); do [[ " $ABSENT " == *" $i "* ]] || VMS+=("hgenai$i"); done
fi
echo "VMs (${#VMS[@]}): ${VMS[*]}"

# 1) start ─────────────────────────────────────────────────────────────────────
echo -e "\n1/4 Starting VMs (2-3 min) ..."
IDS=$(for v in "${VMS[@]}"; do az vm show -g "$RG" -n "$v" --query id -o tsv; done)
az vm start --ids $IDS -o none && echo "   started"

# 2) EY web setting back on hgenai01-22 ────────────────────────────────────────
echo -e "\n2/4 EY web setting (Caddy) on hgenai01-22 ..."
FIXCADDY='if [ -f /etc/caddy/Caddyfile.ey ]; then cp /etc/caddy/Caddyfile.ey /etc/caddy/Caddyfile && systemctl reload caddy && echo CADDY_EY_OK; else echo NO_BACKUP_FILE; fi; grep -oE "(8444|8501)" /etc/caddy/Caddyfile | head -1 | sed "s/^/PORT_/"'
caddy_one() {
  local out
  out=$(az vm run-command invoke -g "$RG" -n "$1" --command-id RunShellScript --scripts "$FIXCADDY" \
        --query "value[0].message" -o tsv 2>&1)
  echo "   $1  $(echo "$out" | grep -oE 'CADDY_EY_OK|NO_BACKUP_FILE') $(echo "$out" | grep -oE 'PORT_[0-9]+' | head -1)"
}
export -f caddy_one; export RG FIXCADDY
LOW=(); for v in "${VMS[@]}"; do n=${v#hgenai}; [ "$((10#$n))" -le 22 ] && LOW+=("$v"); done
if [ ${#LOW[@]} -gt 0 ]; then
  printf "%s\n" "${LOW[@]}" | xargs -P 8 -I{} bash -c 'caddy_one {}'
  echo "   expect CADDY_EY_OK PORT_8444 on every line (PORT_8501 = still Hindalco)"
else
  echo "   none (only hgenai23-31 selected, they were never switched)"
fi

# 2b) packages for the afternoon labs (Langfuse evals, FastAPI deploy) ─────────────
echo -e "\n2b/4 Installing langfuse, fastapi, uvicorn on each VM (in parallel) ..."
PIPCMD='/opt/lab/bin/pip install -q langfuse fastapi uvicorn && chown -R azureuser:azureuser /opt/lab && echo PIP_OK'
pip_one() { echo "   $1 $(az vm run-command invoke -g "$RG" -n "$1" --command-id RunShellScript --scripts "$PIPCMD" --query "value[0].message" -o tsv 2>&1 | grep -oE 'PIP_OK' || echo 'pip FAILED (lab0 will retry)')"; }
export -f pip_one; export PIPCMD
printf "%s\n" "${VMS[@]}" | xargs -P 8 -I{} bash -c 'pip_one {}'

# 3) Day 3 files ───────────────────────────────────────────────────────────────
echo -e "\n3/4 Pushing the latest files from GitHub ..."
./push-labs.sh "${VMS[@]}"

# 4) check the lab URLs ────────────────────────────────────────────────────────
echo -e "\n4/4 Lab URLs (200/302/401 = OK, 502 = web setting or desktop not up yet, wait 1 min and re-run)"
for v in "${VMS[@]}"; do
  n=${v#hgenai}
  if [ "$((10#$n))" -le 22 ]; then u="https://$v-6bbf2.centralindia.cloudapp.azure.com"; else u="https://$v.centralindia.cloudapp.azure.com"; fi
  echo "   $v  $(curl -sk -o /dev/null -m 10 -w '%{http_code}' "$u")  $u"
done
echo -e "\nDone. Stop everything after class:\n  az vm deallocate --no-wait --ids \$(az vm list -g $RG --query \"[?starts_with(name,'hgenai')].id\" -o tsv)"
