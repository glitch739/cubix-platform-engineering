#!/usr/bin/env bash
# Egy környezet törlése. Előbb leveszem az alkalmazást, hogy az ExternalDNS
# kitakarítsa maga után a DNS-rekordokat, és csak utána jön a terraform destroy.
# A repóban lévő state-pillanatképet nem írom felül, az a beadáshoz kell.
#
#   ./scripts/down.sh sbx

set -uo pipefail
source "$(dirname "$0")/common.sh" "$1"

read -r -p "Biztosan törlöd a(z) $NAME környezetet? (igen/nem) " answer
[[ "$answer" == "igen" ]] || { echo "Megszakítva."; exit 0; }

tf_init

if az aks show -g "$NAME-aks" -n "$NAME" -o none 2>/dev/null; then
  step "Alkalmazás eltávolítása, DNS-rekordok takarítása"
  kube_login && {
    helm --kube-context "$NAME" uninstall colors -n colors 2>/dev/null || true
    sleep 90
  }
fi

step "Terraform destroy"
tf destroy -input=false -auto-approve -var-file="$ENV_DIR/terraform.tfvars"

kubectl config delete-context "$NAME" >/dev/null 2>&1 || true

step "Megmaradt resource groupok"
az group list -o table
