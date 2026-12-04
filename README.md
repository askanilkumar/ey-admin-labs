# ey-admin-labs

Trainer scripts for the EY GenAI lab VMs (hgenai01–hgenai30, rg-hindalco-genai, Central India).
Run from Azure Cloud Shell. No passwords or keys are stored here.

## Every Cloud Shell session
```bash
git clone https://github.com/askanilkumar/ey-admin-labs && cd ey-admin-labs
# already cloned?  cd ey-admin-labs && git pull
```

## Scripts
| Script | What it does | Example |
|---|---|---|
| create-vms.sh | Creates new VMs exactly like hgenai03 | `bash create-vms.sh 24 30` |
| setup-vms.sh | Browser desktop + VS Code + Chrome + Python on VMs, same password for all | `PASS='xxxx' bash setup-vms.sh 1 30` |
| vm-setup.sh | Runs inside each VM (called by setup-vms.sh) | – |

Every VM should end with `RESULT: OK`. URLs are written to `ey-access.csv` (not pushed to GitHub).
