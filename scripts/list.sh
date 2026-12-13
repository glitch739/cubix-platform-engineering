#!/usr/bin/env bash
# Segédscript: az oktatói segédscript (segedscript/3-iac-7-homework.sh) parancsai,
# egy környezetre paraméterezve. A végére betettem egy curl hívást is, és minden
# parancs előtt kiírom magát a parancsot, hogy a kimenetben látsszon, mi mit adott.
#
#   ./scripts/list.sh sbx > kimenetek/segedscript-sbx.txt 2>&1

set -uo pipefail
source "$(dirname "$0")/common.sh" "$1"

run() { printf '\n$ %s\n' "$*"; "$@"; }

tf_init

run az group list -o table
run az aks list -o table
run az network vnet list --resource-group "$NAME-aks-nodes" -o table
run az network dns zone list -o table

# A bejegyzett DNS nevek listája
run az network dns record-set list --resource-group "$NAME-dns" --zone-name "$ZONE" -o table

# Kubernetesen belüli erőforrások listája és státusza
run kubectl --context "$NAME" get -A pods,ingress,ClusterIssuer,secrets,namespace

# Managed identity és federated credential
run az identity list -o table
run az identity federated-credential list --resource-group "$NAME-aks" --identity-name "$NAME-externaldns" -o table

# Group and role assignment
run az ad group list -o table
run az role assignment list --all -o table

# Terraform
run terraform -chdir="$REPO_ROOT/terraform" state list

# Elérés
run curl -sSI "https://$APP_HOST"
