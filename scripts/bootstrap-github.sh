#!/usr/bin/env bash
# A GitHub Actions és az Azure összekötése, egyszer kell lefuttatni.
#
#   ./scripts/bootstrap-github.sh
#
# Létrehozza vagy ellenőrzi (újrafuttatható):
#   - a github-repos managed identityt a course-baseline RG-ben
#   - a federated credentialöket a main ágra és a pull requestekre (titok nélkül)
#   - az Azure-jogokat: Owner az előfizetésen, Storage Blob Data Contributor a state-en
#   - az Entra ID szerepköröket: Groups Administrator (a Terraform csoportot hoz
#     létre), Directory Readers (felhasználók és csoportok olvasása),
#     Application Developer (az Argo CD belépéséhez app registrationt hoz létre)
#   - a repó secretjeit: AZURE_CLIENT_ID, AZURE_TENANT_ID, AZURE_SUBSCRIPTION_ID
#
# A saját felhasználómmal futtatom (az login + gh auth login).

set -euo pipefail

RG=course-baseline
LOCATION=swedencentral
IDENTITY=github-repos
STATE_SA=platencbglitch739
REPO=${REPO:-glitch739/cubix-platform-engineering}
BRANCH=${BRANCH:-main}

ROLE_GROUPS_ADMIN=fdd7a751-b60b-444a-984c-02652fe8fa1c
ROLE_DIRECTORY_READERS=88d8e3e3-8f55-4a1e-953a-9b9898b8876b
ROLE_APPLICATION_DEVELOPER=cf1c38e5-3621-4004-a7cb-879624dced7c

step() { printf '\n==> %s\n' "$1"; }
retry() { for i in 1 2 3 4 5 6; do "$@" && return 0; echo "  újra ($i/6)..."; sleep 20; done; return 1; }

SUBSCRIPTION_ID=$(az account show --query id -o tsv)
TENANT_ID=$(az account show --query tenantId -o tsv)

step "Managed identity: $RG/$IDENTITY"
az identity show -g "$RG" -n "$IDENTITY" -o none 2>/dev/null \
  || az identity create -g "$RG" -n "$IDENTITY" -l "$LOCATION" -o none
CLIENT_ID=$(az identity show -g "$RG" -n "$IDENTITY" --query clientId -o tsv)
PRINCIPAL_ID=$(az identity show -g "$RG" -n "$IDENTITY" --query principalId -o tsv)

step "Federated credentialök ($REPO)"
# A GitHub újabban a módosíthatatlan azonosítókkal is küldheti a "sub" mezőt
# (repo:owner@id/repo@id:...). Mindkét formát felveszem, így bármelyik működik.
OWNER_ID=$(gh api "repos/$REPO" --jq .owner.id)
REPO_ID=$(gh api "repos/$REPO" --jq .id)
OLD="repo:$REPO"
NEW="repo:${REPO%%/*}@$OWNER_ID/${REPO##*/}@$REPO_ID"
# név|subject párok (a macOS bash 3-as, ezért nem asszociatív tömb)
CREDS=(
  "main|$OLD:ref:refs/heads/$BRANCH"
  "pull-request|$OLD:pull_request"
  "main-id|$NEW:ref:refs/heads/$BRANCH"
  "pull-request-id|$NEW:pull_request"
)
for pair in "${CREDS[@]}"; do
  name=${pair%%|*}
  subject=${pair#*|}
  if az identity federated-credential show -g "$RG" --identity-name "$IDENTITY" -n "$name" -o none 2>/dev/null; then
    echo "  megvan: $name"
  else
    az identity federated-credential create -g "$RG" --identity-name "$IDENTITY" -n "$name" \
      --issuer https://token.actions.githubusercontent.com \
      --subject "$subject" --audiences api://AzureADTokenExchange -o none
    echo "  létrehozva: $name -> $subject"
  fi
done

step "Azure-jogok"
assign() {
  if [[ -n $(az role assignment list --assignee "$PRINCIPAL_ID" --role "$1" --scope "$2" --query "[].id" -o tsv) ]]; then
    echo "  megvan: $1"
  else
    retry az role assignment create --assignee-object-id "$PRINCIPAL_ID" \
      --assignee-principal-type ServicePrincipal --role "$1" --scope "$2" -o none
    echo "  kiosztva: $1"
  fi
}
assign "Owner" "/subscriptions/$SUBSCRIPTION_ID"
assign "Storage Blob Data Contributor" "$(az storage account show -g "$RG" -n "$STATE_SA" --query id -o tsv)"

step "Entra ID szerepkörök"
directory_role() {
  local count
  count=$(az rest --method GET \
    --url "https://graph.microsoft.com/v1.0/roleManagement/directory/roleAssignments?\$filter=principalId eq '$PRINCIPAL_ID' and roleDefinitionId eq '$1'" \
    --query "length(value)" -o tsv)
  if [[ "$count" != "0" ]]; then
    echo "  megvan: $2"
  else
    retry az rest --method POST \
      --url https://graph.microsoft.com/v1.0/roleManagement/directory/roleAssignments \
      --headers Content-Type=application/json \
      --body "{\"principalId\":\"$PRINCIPAL_ID\",\"roleDefinitionId\":\"$1\",\"directoryScopeId\":\"/\"}" -o none
    echo "  kiosztva: $2"
  fi
}
directory_role "$ROLE_GROUPS_ADMIN" "Groups Administrator"
directory_role "$ROLE_DIRECTORY_READERS" "Directory Readers"
directory_role "$ROLE_APPLICATION_DEVELOPER" "Application Developer"

step "GitHub secretek ($REPO)"
gh secret set AZURE_CLIENT_ID -R "$REPO" -b "$CLIENT_ID"
gh secret set AZURE_TENANT_ID -R "$REPO" -b "$TENANT_ID"
gh secret set AZURE_SUBSCRIPTION_ID -R "$REPO" -b "$SUBSCRIPTION_ID"
gh secret list -R "$REPO"

echo
echo "Kész. Ellenőrzés: az Actions fülön a Terraform workflow-t kézzel is elindíthatom."
