# ey-admin-labs

Trainer scripts for the EY GenAI lab VMs (hgenai01–hgenai31, rg-hindalco-genai, Central India).
Run from Azure Cloud Shell. No passwords or keys are stored here.

## Every Cloud Shell session
```bash
git clone https://github.com/askanilkumar/ey-admin-labs && cd ey-admin-labs
# already cloned?  cd ey-admin-labs && git pull
```

## Scripts
| Script | What it does | Example |
|---|---|---|
| create-vms.sh | Creates new VMs exactly like hgenai03 | `bash create-vms.sh 24 31` |
| setup-vms.sh | Browser desktop + VS Code + Chrome + Python on VMs, same password for all | `PASS='xxxx' bash setup-vms.sh 1 31` |
| vm-setup.sh | Runs inside each VM (called by setup-vms.sh) | – |
| push-labs.sh | Copies lab files from GitHub `askanilkumar/EY_GENAI_DEC26` to the VMs (safe: never overwrites participant edits) | `bash push-labs.sh hgenai31` then `bash push-labs.sh` |
| collect.sh | Collects each participant's progress into `collected/class_dayN.json` + leaderboard, then publishes a first-names-only copy to branch `data` of EY_GENAI_DEC26 (dashboard loads it by itself) | `./collect.sh` (day picked by date) |

Lab folder on every VM: `/home/azureuser/labs/EY_GENAI_DEC26`

## Dashboard auto-publish (GitHub token)
One time on GitHub: Settings → Developer settings → Fine-grained tokens → Generate.
Repository access: only `EY_GENAI_DEC26`. Permissions: Contents = Read and write. Expiry: 31 Dec 2026.

Each Cloud Shell session (skip if `ls ~/secrets/gh_token` shows the file):
```bash
mkdir -p ~/secrets && read -s -p "Paste token: " T && echo "$T" > ~/secrets/gh_token && chmod 600 ~/secrets/gh_token && unset T; echo
```
Dashboard: https://askanilkumar.github.io/EY_GENAI_DEC26/dashboard/ (refreshes every 2 min; 🔄 to force).
