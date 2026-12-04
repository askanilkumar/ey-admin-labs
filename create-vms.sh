#!/usr/bin/env bash
# Create new VMs exactly like hgenai03 (Ubuntu 24.04, Standard_B2s_v2, Standard security, same VNet/subnet).
# Creates the VM only - run setup-vms.sh afterwards for the desktop.
# Usage:  bash create-vms.sh 23        -> creates hgenai23
#         bash create-vms.sh 24 30     -> creates hgenai24 .. hgenai30
RG=rg-hindalco-genai
SUBNET=$(az network vnet subnet show -g $RG --vnet-name hgenai01VNET -n hgenai01Subnet --query id -o tsv)
FROM=$1; TO=${2:-$1}
[ -z "$FROM" ] && { echo "Usage: bash create-vms.sh 23   or   bash create-vms.sh 24 30"; exit 1; }

for n in $(seq -f "%02g" $FROM $TO); do
  VM=hgenai$n
  echo "== Creating $VM"
  az vm create -g $RG -n $VM \
    --image Canonical:ubuntu-24_04-lts:server:latest \
    --size Standard_B2s_v2 \
    --security-type Standard \
    --admin-username azureuser --generate-ssh-keys \
    --subnet "$SUBNET" \
    --public-ip-sku Standard --public-ip-address-dns-name $VM \
    -o none \
  && az vm open-port -g $RG -n $VM --port 80  --priority 900 -o none \
  && az vm open-port -g $RG -n $VM --port 443 --priority 901 -o none \
  && echo "   OK  $VM -> https://$VM.centralindia.cloudapp.azure.com" \
  || echo "   FAILED  $VM  (check: az vm list -g $RG -o table)"
done
