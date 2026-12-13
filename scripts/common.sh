# shellcheck shell=bash
# Közös függvények a scriptekhez. Használat: source "$(dirname "$0")/common.sh" <env>

ENV=${1:?Add meg a környezetet: sbx vagy dev}
[[ "$ENV" == "sbx" || "$ENV" == "dev" ]] || { echo "A környezet sbx vagy dev lehet." >&2; exit 1; }

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
ENV_DIR="$REPO_ROOT/envs/$ENV"
NAME="project-x-$ENV"
ZONE="project-x.$ENV.glitch739.az.cubix-pe.hu"
APP_HOST="colors.$ZONE"
ACME_EMAIL=${ACME_EMAIL:-szilagyi.gabor739@gmail.com}

step() { printf '\n==> %s\n' "$1"; }

tf() { terraform -chdir="$REPO_ROOT/terraform" "$@"; }

tf_init() {
  tf init -input=false -reconfigure -backend-config="$ENV_DIR/backend.hcl" >/dev/null
}

tf_out() { tf output -raw "$1"; }

kube_login() {
  az aks get-credentials -g "$NAME-aks" -n "$NAME" --overwrite-existing >/dev/null
  kubelogin convert-kubeconfig -l azurecli
  echo "Várakozás a klaszterhozzáférésre (Entra csoport jogosultság)..."
  for i in $(seq 40); do
    kubectl --context "$NAME" auth can-i '*' '*' --all-namespaces >/dev/null 2>&1 && return 0
    if (( i == 8 )); then
      # Az új csoporttagság csak friss tokenben látszik, ezért újra bejelentkezem.
      echo "Még nincs hozzáférés: új bejelentkezés kell, hogy a token tartalmazza az új csoportot."
      az logout && az login --only-show-errors >/dev/null
    fi
    (( i == 40 )) && { echo "10 perc után sincs hozzáférés." >&2; return 1; }
    sleep 15
  done
}
