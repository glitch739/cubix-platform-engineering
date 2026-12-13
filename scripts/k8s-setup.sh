#!/usr/bin/env bash
# A Kubernetesen belüli rész, amit a feladat szerint kézzel csinálok:
# Traefik, ExternalDNS, cert-manager, colors-demo-app.
# A Terraform outputjait és a k8s/generated/<env>/ alá generált fájlokat használja.
#
#   ./scripts/k8s-setup.sh sbx

set -euo pipefail
source "$(dirname "$0")/common.sh" "$1"

GEN="$REPO_ROOT/k8s/generated/$ENV"
[[ -f "$GEN/external-dns.values.yaml" ]] || { echo "Hiányzik: $GEN. Előbb: terraform apply." >&2; exit 1; }

K=(kubectl --context "$NAME")
H=(helm --kube-context "$NAME")

step "Helm repók"
helm repo add traefik https://traefik.github.io/charts >/dev/null
helm repo add jetstack https://charts.jetstack.io >/dev/null
helm repo add external-dns https://kubernetes-sigs.github.io/external-dns/ >/dev/null
helm repo update >/dev/null

step "Traefik"
"${H[@]}" upgrade --install traefik traefik/traefik \
  -n ingress-controller --create-namespace \
  --set providers.kubernetesIngress.publishedService.enabled=true --wait

step "ExternalDNS"
"${K[@]}" create namespace external-dns --dry-run=client -o yaml | "${K[@]}" apply -f -
"${K[@]}" -n external-dns create secret generic external-dns-azure \
  --from-file=azure.json="$GEN/azure.json" --dry-run=client -o yaml | "${K[@]}" apply -f -
"${H[@]}" upgrade --install external-dns external-dns/external-dns \
  -n external-dns -f "$GEN/external-dns.values.yaml" --wait

step "cert-manager és ClusterIssuer"
"${H[@]}" upgrade --install cert-manager jetstack/cert-manager \
  -n cert-manager --create-namespace --set crds.enabled=true --wait
sed "s/\${ACME_EMAIL}/$ACME_EMAIL/" "$REPO_ROOT/k8s/cluster-issuer.yaml" | "${K[@]}" apply -f -

step "colors-demo-app: https://$APP_HOST"
"${H[@]}" upgrade --install \
  --namespace=colors --create-namespace \
  colors \
  oci://docker.io/ecklm/colors-demo-app \
  --set ingress.host="$APP_HOST" \
  --set ingress.annotations."cert-manager\.io/cluster-issuer"=letsencrypt \
  --wait

echo "Várakozás az ExternalDNS által létrehozott A rekordra..."
for _ in $(seq 40); do
  az network dns record-set a show -g "$NAME-dns" -z "$ZONE" -n colors -o none 2>/dev/null && break
  sleep 15
done

echo "Várakozás a tanúsítványra..."
for _ in $(seq 20); do
  "${K[@]}" -n colors wait --for=condition=Ready certificate --all --timeout=30s >/dev/null 2>&1 && break
done
"${K[@]}" -n colors get certificate
curl -sSI "https://$APP_HOST" | head -n 1 || true
