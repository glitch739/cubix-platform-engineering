# Cubix Platform Engineering – project-x

**4. hét – Pipeline Terraform** (`week4-pipeline-tf` tag)

Ezen a héten a Terraformot átköltöztettem GitHub Actionsbe, és a Kubernetesen belüli részt is Terraformból telepítem (Helm provider). Pull requestre `fmt`, `validate` és `plan` fut minden környezetre, a mainre csak pull requesttel lehet bejutni, és merge után a pipeline `apply`-t futtat. Új környezetet úgy igénylek, hogy pull requestben felveszek egy új `envs/<env>.tfvars` fájlt.

## Mit hol találsz

| Mi | Hol |
|---|---|
| Környezetigénylési leírás | [`dokumentacio/kornyezetigenyles.md`](dokumentacio/kornyezetigenyles.md) |
| Terraform-kód | [`terraform/`](terraform/) |
| Környezetek (egy fájl = egy workspace) | [`envs/`](envs/) |
| Igénylési sablon | [`envs/_sablon.tfvars.example`](envs/_sablon.tfvars.example) |
| Pipeline | [`.github/workflows/terraform.yml`](.github/workflows/terraform.yml) |
| Lebontás (kézi indítás) | [`.github/workflows/terraform-destroy.yml`](.github/workflows/terraform-destroy.yml) |
| Egyszeri beállítások | [`scripts/bootstrap-github.sh`](scripts/bootstrap-github.sh), [`scripts/github-ruleset.sh`](scripts/github-ruleset.sh) |
| Segédscript | [`scripts/list.sh`](scripts/list.sh) |
| Igénylő űrlap | https://docs.google.com/forms/d/e/1FAIpQLSc3HI1KEyk80aImIgKiyYEFmSlIoiTS9tyST_AFumNYiUwySA/viewform |

## Felépítés

```text
terraform/
  provider.tf      azurerm, azuread, helm, time provider; azurerm backend
  common.tf        közös változók, névkonvenció, workspace_guard
  aks.tf           AKS, platform-admins csoport, szerepkörök
  dns.tf           gyermekzóna és NS delegálás
  external-dns.tf  ExternalDNS identity, federated credential, jogok, Helm release
  ingress.tf       Traefik
  cert-manager.tf  cert-manager és a ClusterIssuer (bedag/raw charttal)
  demo-app.tf      colors-demo-app
  outputs.tf
envs/<env>.tfvars  környezetenkénti bemenetek
.github/           pipeline, lebontó workflow, pull request sablon
scripts/           egyszeri beállítások, helyi futtatás, segédscript
```

## Hogyan működik

- **Workspace-ek.** A backend kulcsa fix (`project-x.tfstate`), a környezeteket workspace választja el, a state így blobonként külön van (`project-x.tfstateenv:sbx`, `project-x.tfstateenv:dev`). A `workspace_guard` megállítja a plant, ha a workspace és a tfvars nem ugyanarra a környezetre vonatkozik.
- **Hitelesítés.** A pipeline a `github-repos` managed identityvel jelentkezik be (`course-baseline` RG), workload identity federationnel, titok nélkül. Joga: Owner az előfizetésen, Storage Blob Data Contributor a state-en, Groups Administrator és Directory Readers az Entra ID-ban.
- **Pull request.** Minden környezetre lefut az `fmt`, a `validate` és a `plan`. Az eredményeket a `Terraform Plan` check összesíti, ez a merge feltétele.
- **Main.** Merge után újra lefut a plan, és az apply pontosan ezt a mentett plant hajtja végre.
- **Ruleset a mainen.** Csak pull requesttel lehet bejutni, a `Terraform Plan` kötelező, a branch-nek naprakésznek kell lennie, és csak merge commit engedélyezett (semi-linear history).

## Egyszeri beállítás

```bash
./scripts/bootstrap-github.sh   # identity, federated credential, jogok, secretek
git push                        # első feltöltés közvetlenül a mainre
./scripts/github-ruleset.sh     # innentől csak pull requesttel
```

## Helyi futtatás

Normál esetben a pipeline futtatja a Terraformot. Hibakereséshez helyben is lehet:

```bash
./scripts/tf.sh sbx plan
```
