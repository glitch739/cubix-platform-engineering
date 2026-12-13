#!/usr/bin/env bash
# A Terraform state tárolójának egyszeri létrehozása (course-baseline RG).
# Ez a tyúk-tojás rész: a state tárolóját nem kezelheti az a Terraform,
# amelyiknek a state-jét tárolja, ezért ezt egyszer, kézzel futtatom.
#
#   ./scripts/bootstrap-state.sh

set -euo pipefail

RG=course-baseline
SA=platencbglitch739
CONTAINER=tfstate

az provider register --namespace Microsoft.Storage --wait

if ! az storage account show -g "$RG" -n "$SA" -o none 2>/dev/null; then
  az storage account create -g "$RG" -n "$SA" -l swedencentral \
    --sku Standard_LRS --kind StorageV2 \
    --min-tls-version TLS1_2 --allow-blob-public-access false -o none
fi

SA_ID=$(az storage account show -g "$RG" -n "$SA" --query id -o tsv)
ME=$(az ad signed-in-user show --query id -o tsv)

# A backend Entra ID-val (use_azuread_auth) éri el a state-et, ehhez ez a szerep kell.
az role assignment create --assignee-object-id "$ME" --assignee-principal-type User \
  --role "Storage Blob Data Contributor" --scope "$SA_ID" -o none 2>/dev/null || true

echo "Várakozás a jogosultságra, majd a konténer létrehozása..."
for i in $(seq 20); do
  if az storage container create --account-name "$SA" -n "$CONTAINER" --auth-mode login -o none 2>/dev/null; then
    echo "Kész: $SA / $CONTAINER"
    exit 0
  fi
  (( i == 20 )) && { echo "A konténert nem sikerült létrehozni." >&2; exit 1; }
  sleep 15
done
