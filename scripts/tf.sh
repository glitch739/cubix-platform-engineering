#!/usr/bin/env bash
# Terraform helyben futtatva, ugyanúgy, ahogy a pipeline teszi.
# Normál esetben a pipeline futtatja; ezt hibakereséshez használom.
#
#   ./scripts/tf.sh sbx plan
#   ./scripts/tf.sh dev apply
#   ./scripts/tf.sh dev destroy

set -euo pipefail

ENV=${1:?Add meg a környezetet, pl. sbx}
CMD=${2:-plan}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
VARS="$ROOT/envs/$ENV.tfvars"
[[ -f "$VARS" ]] || { echo "Nincs ilyen környezet: $VARS" >&2; exit 1; }

tf() { terraform -chdir="$ROOT/terraform" "$@"; }

tf init -input=false >/dev/null
tf workspace select -or-create "$ENV"
tf "$CMD" -var-file="$VARS"
