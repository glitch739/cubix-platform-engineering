#!/usr/bin/env bash
# A repó publikálása GitHubra és a beadási tag elhelyezése.
#
#   ./scripts/publish.sh                     # repó: glitch739/cubix-platform-engineering, tag: week3-iac
#   REPO=masik-nev TAG=week3-iac ./scripts/publish.sh

set -euo pipefail
cd "$(dirname "$0")/.."

OWNER=$(gh api user --jq .login)
REPO=${REPO:-cubix-platform-engineering}
TAG=${TAG:-week3-iac}

# A beadáshoz kell a két state-pillanatkép és a két segédscript-kimenet.
missing=0
for f in envs/sbx/state/project-x-sbx.tfstate envs/dev/state/project-x-dev.tfstate \
         kimenetek/segedscript-sbx.txt kimenetek/segedscript-dev.txt; do
  [[ -s "$f" ]] || { echo "Hiányzik vagy üres: $f"; missing=1; }
done
if (( missing )); then
  read -r -p "Így is publikáljam? (igen/nem) " a
  [[ "$a" == "igen" ]] || exit 1
fi

[[ -d .git ]] || git init -q -b main
git add -A
git diff --cached --quiet || git commit -q -m "3. hét: Infrastructure as Code (Terraform)"

if ! gh repo view "$OWNER/$REPO" >/dev/null 2>&1; then
  gh repo create "$OWNER/$REPO" --public --source . --remote origin \
    --description "Cubix Platform Engineering – project-x" --push
else
  git remote get-url origin >/dev/null 2>&1 || git remote add origin "https://github.com/$OWNER/$REPO.git"
  git push -u origin main
fi

# A tag mindig a legutolsó commitra mutasson.
git tag -f "$TAG"
git push -f origin "refs/tags/$TAG"

echo
echo "Repó:  https://github.com/$OWNER/$REPO"
echo "Tag:   https://github.com/$OWNER/$REPO/tree/$TAG"
