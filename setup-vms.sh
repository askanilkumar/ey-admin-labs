#!/usr/bin/env bash
# Install the browser desktop + tools on hgenaiNN VMs (runs vm-setup.sh inside each VM, in parallel).
# Needs vm-setup.sh in the same folder. Password: letters and digits only, same for all VMs.
# Usage:  PASS='Ey2026Lab' bash setup-vms.sh 23        -> hgenai23 only (test first)
#         PASS='Ey2026Lab' bash setup-vms.sh 1 30      -> hgenai01 .. hgenai30
RG=rg-hindalco-genai
FROM=$1; TO=${2:-$1}
[ -z "$FROM" ] && { echo "Usage: PASS='Ey2026Lab' bash setup-vms.sh 23"; exit 1; }
[[ "$PASS" =~ ^[A-Za-z0-9]{8,}$ ]] || { echo "Set PASS: 8+ letters/digits only, e.g. PASS='Ey2026Lab'"; exit 1; }

[ -f ey-access.csv ] || echo "vm,url,username,password" > ey-access.csv

for n in $(seq -f "%02g" $FROM $TO); do
  VM=hgenai$n
  az vm start -g $RG -n $VM -o none 2>/dev/null

  # URL: keep existing DNS name, else create one = vm name
  FQDN=$(az vm show -d -g $RG -n $VM --query fqdns -o tsv)
  if [ -z "$FQDN" ]; then
    PIP=$(az vm list-ip-addresses -g $RG -n $VM --query "[0].virtualMachine.network.publicIpAddresses[0].id" -o tsv)
    az network public-ip update --ids "$PIP" --dns-name $VM -o none
    FQDN=$(az vm show -d -g $RG -n $VM --query fqdns -o tsv)
  fi

  # Ports 80 + 443 (skip quietly if a rule already exists)
  az vm open-port -g $RG -n $VM --port 80  --priority 900 -o none 2>/dev/null || true
  az vm open-port -g $RG -n $VM --port 443 --priority 901 -o none 2>/dev/null || true

  sed -e "s/__FQDN__/$FQDN/" -e "s/__PASSWORD__/$PASS/" vm-setup.sh > ci-$VM.sh
  echo "== $VM : setup started  (https://$FQDN)"
  ( OUT=$(az vm run-command invoke -g $RG -n $VM --command-id RunShellScript --scripts @ci-$VM.sh \
            --query "value[0].message" -o tsv 2>&1)
    LINE=$(echo "$OUT" | grep -E "RESULT" | tail -1)
    echo "   $VM: ${LINE:-NO RESULT - check with: az vm run-command invoke -g $RG -n $VM --command-id RunShellScript --scripts 'tail -20 /var/log/lab-setup.log'}" ) &

  grep -q "^$VM," ey-access.csv || echo "$VM,https://$FQDN,azureuser,$PASS" >> ey-access.csv
done

echo "Waiting for all VMs (about 15-20 min)..."
wait
echo "Done. Every VM above should say 'RESULT: OK'. URLs are in ey-access.csv"
