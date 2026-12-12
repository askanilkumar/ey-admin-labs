#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# push-labs.sh — put the latest lab files from GitHub onto the lab VMs.
#
#   ./push-labs.sh hgenai31            # test on your own VM first
#   ./push-labs.sh                     # all VMs hgenai01..hgenai31
#   FORCE=1 ./push-labs.sh hgenai07    # overwrite EVERYTHING (wipes participant edits)
#   FIX="day1/labs/lab4_semantic_search.py" ./push-labs.sh   # overwrite just this file
#   LAB_ENV=./lab.env ./push-labs.sh   # also replace ~/labs/.env (e.g. switch to backup endpoint)
#
# Safe by default: new files are added; Quest pages, data, _shared and helper
# scripts are refreshed; lab .py files that participants may have edited are
# NOT overwritten. Their progress/, submissions/ and student_config.json are never touched.
# ─────────────────────────────────────────────────────────────────────────────
set -u
RG=${RG:-rg-hindalco-genai}
REPO=${REPO:-askanilkumar/EY_GENAI_DEC26}
BRANCH=${BRANCH:-main}
FORCE=${FORCE:-0}
FIX=${FIX:-}
PAR=${PAR:-8}
VMS=("$@"); [ ${#VMS[@]} -eq 0 ] && VMS=($(seq -f "hgenai%02g" 1 31))

ENV_B64=""
if [ -n "${LAB_ENV:-}" ]; then
  [ -f "$LAB_ENV" ] || { echo "LAB_ENV file not found: $LAB_ENV"; exit 1; }
  ENV_B64=$(base64 -w0 "$LAB_ENV")
fi

REMOTE=$(cat <<REMOTE_SCRIPT
set -e
D=/home/azureuser/labs/EY_GENAI_DEC26
T=\$(mktemp -d)
curl -fsSL https://codeload.github.com/$REPO/tar.gz/$BRANCH -o \$T/r.tgz
mkdir -p \$D
if [ "$FORCE" = "1" ]; then
  tar -xzf \$T/r.tgz -C \$D --strip-components=1 --overwrite
else
  tar -xzf \$T/r.tgz -C \$D --strip-components=1 --skip-old-files
  tar -xzf \$T/r.tgz -C \$D --strip-components=1 --overwrite --wildcards \
    '*/_shared/*' '*/dashboard/*' '*/day*/*.html' '*/day*/labs/data/*' \
    '*/day*/rag/*' '*/day*/pages/*' '*/day*/app.py' '*/day*/common.py' '*/.streamlit/*' \
    '*/day*/mini_project/sample_docs/*' '*/day*/mini_project/chat_app.py' \
    '*/day3/agentkit/*' '*/day3/capstone/kitbase.py' '*/day3/capstone/harness.py' '*/day3/capstone/ui.py' \
    '*/day3/capstone/PROMPTS.md' '*/day3/capstone/README.md' '*/day3/capstone/*/data/*' '*/day3/capstone/*/tests.json' \
    '*/day3/labs/lab7_capstone.py' '*/day3/deploy/*' '*/day3/capstone/try.py' \
    '*/setup_check.py' '*/sync.py' '*/catchup.py' '*/requirements.txt' '*/README.md' 2>/dev/null || true
  for f in $FIX; do tar -xzf \$T/r.tgz -C \$D --strip-components=1 --overwrite --wildcards "*/\$f" || echo "FIX not found: \$f"; done
fi
if [ -n "$ENV_B64" ]; then
  echo "$ENV_B64" | base64 -d > /home/azureuser/labs/.env
  chmod 600 /home/azureuser/labs/.env
fi
chown -R azureuser:azureuser /home/azureuser/labs
rm -rf \$T
echo "PUSH_OK \$(find \$D -type f | wc -l) files"
REMOTE_SCRIPT
)

push_one() {
  local vm=$1 out
  out=$(az vm run-command invoke -g "$RG" -n "$vm" --command-id RunShellScript \
        --scripts "$REMOTE" --query "value[0].message" -o tsv 2>&1)
  if echo "$out" | grep -q PUSH_OK; then
    echo "✅ $vm  $(echo "$out" | grep -o 'PUSH_OK.*')"
  else
    echo "❌ $vm  $(echo "$out" | tail -3 | tr '\n' ' ' | cut -c1-200)"
  fi
}
export -f push_one; export RG REMOTE
echo "Pushing $REPO@$BRANCH to ${#VMS[@]} VM(s) (FORCE=$FORCE${FIX:+, FIX=$FIX}${LAB_ENV:+, new .env}) ..."
printf "%s\n" "${VMS[@]}" | xargs -P "$PAR" -I{} bash -c 'push_one {}'
