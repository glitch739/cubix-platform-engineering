#!/usr/bin/env bash
# A main ág védelme rulesettel. Az első feltöltés után futtatom, mert utána
# közvetlenül már nem lehet a mainre pusholni.
#
#   ./scripts/github-ruleset.sh
#
# Szabályok a main ágon:
#   - csak pull requesten keresztül kerülhet bele kód
#   - kötelező check: "Terraform Plan" (fmt, validate, plan minden környezetre)
#   - a branch-nek naprakésznek kell lennie a mainhez képest
#   - csak merge commit engedélyezett, így a history semi-linear marad
#   - force push és a main törlése tiltva

set -euo pipefail

REPO=${REPO:-glitch739/cubix-platform-engineering}
NAME="main – pull request + terraform plan"
CHECK="Terraform Plan"

body=$(jq -n --arg name "$NAME" --arg check "$CHECK" '{
  name: $name,
  target: "branch",
  enforcement: "active",
  conditions: { ref_name: { include: ["refs/heads/main"], exclude: [] } },
  rules: [
    { type: "deletion" },
    { type: "non_fast_forward" },
    { type: "pull_request", parameters: {
        required_approving_review_count: 0,
        dismiss_stale_reviews_on_push: false,
        require_code_owner_review: false,
        require_last_push_approval: false,
        required_review_thread_resolution: false,
        allowed_merge_methods: ["merge"] } },
    { type: "required_status_checks", parameters: {
        strict_required_status_checks_policy: true,
        do_not_enforce_on_create: false,
        required_status_checks: [ { context: $check, integration_id: 15368 } ] } }
  ] }')

id=$(gh api "repos/$REPO/rulesets" --jq ".[] | select(.name == \"$NAME\") | .id")
if [[ -n "$id" ]]; then
  gh api -X PUT "repos/$REPO/rulesets/$id" --input - <<<"$body" >/dev/null
  echo "Ruleset frissítve (id: $id)"
else
  gh api -X POST "repos/$REPO/rulesets" --input - <<<"$body" --jq '"Ruleset létrehozva (id: \(.id))"'
fi

# Merge után a branch automatikusan törlődjön, ne gyűljenek a régiek.
gh repo edit "$REPO" --delete-branch-on-merge
