#!/usr/bin/env bash
# Ezzel húzok fel egy teljes környezetet:
#   1. terraform apply (Azure + Entra ID)
#   2. kézi Kubernetes-rész (k8s-setup.sh)
#   3. state-pillanatkép a repóba és a segédscript kimenete
#
#   ./scripts/up.sh sbx
#   AUTO_APPROVE=1 ./scripts/up.sh dev

set -euo pipefail
source "$(dirname "$0")/common.sh" "$1"

step "Terraform init ($NAME)"
tf_init

step "Terraform plan és apply"
tf plan -input=false -var-file="$ENV_DIR/terraform.tfvars" -out="$ENV.tfplan"
if [[ "${AUTO_APPROVE:-0}" != "1" ]]; then
  read -r -p "Alkalmazzam a fenti tervet? (igen/nem) " answer
  [[ "$answer" == "igen" ]] || { echo "Megszakítva."; exit 0; }
fi
tf apply -input=false "$ENV.tfplan"
rm -f "$REPO_ROOT/terraform/$ENV.tfplan"

step "Klaszterhozzáférés"
kube_login

"$REPO_ROOT/scripts/k8s-setup.sh" "$ENV"

step "State-pillanatkép: envs/$ENV/state/"
tf state pull > "$ENV_DIR/state/$NAME.tfstate"
tf state list > "$ENV_DIR/state/$NAME.state-list.txt"

step "Segédscript kimenete: kimenetek/segedscript-$ENV.txt"
"$REPO_ROOT/scripts/list.sh" "$ENV" > "$REPO_ROOT/kimenetek/segedscript-$ENV.txt" 2>&1 || true

step "Kész: https://$APP_HOST"
echo "Törlés, ha már nem kell: ./scripts/down.sh $ENV"
