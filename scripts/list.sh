#!/usr/bin/env bash
# Segédscript: az oktatói segédscript (segedscript/5-argocd-basics-5-homework.sh) parancsai,
# egy környezetre paraméterezve. A végére betettem egy curl hívást is, és minden
# parancs előtt kiírom magát a parancsot, hogy a kimenetben látsszon, mi mit adott.
#
#   ./scripts/list.sh sbx > kimenetek/segedscript-sbx.txt 2>&1

set -uo pipefail

ENV=${1:?Add meg a környezetet, pl. sbx}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
NAME="project-x-$ENV"
ZONE="project-x.$ENV.glitch739.az.cubix-pe.hu"

run() { printf '\n$ %s\n' "$*"; "$@"; }

az aks get-credentials -g "$NAME-aks" -n "$NAME" --overwrite-existing >/dev/null 2>&1
kubelogin convert-kubeconfig -l azurecli
terraform -chdir="$ROOT/terraform" init -input=false >/dev/null
terraform -chdir="$ROOT/terraform" workspace select "$ENV" >/dev/null

run az group list -o table
run az aks list -o table
run az network vnet list --resource-group "$NAME-aks-nodes" -o table
run az network dns zone list -o table

# A bejegyzett DNS nevek listája
run az network dns record-set list --resource-group "$NAME-dns" --zone-name "$ZONE" -o table

# Kubernetesen belüli erőforrások listája és státusza
run kubectl --context "$NAME" get -A pods,ingress,ClusterIssuer,secrets,namespace,apps,appprojects,appsets

# Managed identity és federated credential
run az identity list -o table
run az identity federated-credential list --resource-group "$NAME-aks" --identity-name "$NAME-externaldns" -o table

# Group and role assignment
run az ad group list -o table
run az role assignment list --all -o table
run az ad sp list -o table

# Terraform
run terraform -chdir="$ROOT/terraform" workspace list
run terraform -chdir="$ROOT/terraform" state list

# Elérés
run curl -sSI "https://colors.$ZONE"
run curl -sSI "https://argocd.$ZONE"
