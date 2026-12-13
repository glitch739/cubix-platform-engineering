# Cubix Platform Engineering – project-x

**5. hét – ArgoCD alapok** (`week5-argocd-basics` tag)

Ezen a héten Argo CD került a környezetekbe. A Terraform már csak az Argo CD-t telepíti közvetlenül Helmmel, a Traefik, az ExternalDNS, a cert-manager, a ClusterIssuer és a colors-demo-app Argo CD Application lett, AutoSynccel és finalizerrel, a `platform` vagy a `product` projektben. Az Argo CD-be Entra ID-val lehet belépni, admin jelszó és client secret nélkül.

A pipeline a 4. hétről maradt: pull requestre `fmt`, `validate` és `plan` fut minden környezetre, a mainre csak pull requesttel lehet bejutni, merge után `apply` fut, és most már azt is ellenőrzi, hogy az Argo CD appok `Synced` és `Healthy` állapotba kerültek. Új környezetet úgy igénylek, hogy pull requestben felveszek egy új `envs/<env>.tfvars` fájlt.

Korábbi hetek: `week3-iac`, `week4-pipeline-tf` tag.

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
| Segédscript | [`scripts/list.sh`](scripts/list.sh) (az oktatói: [`segedscript/5-argocd-basics-5-homework.sh`](segedscript/5-argocd-basics-5-homework.sh)) |
| Igénylő űrlap | https://docs.google.com/forms/d/e/1FAIpQLSc3HI1KEyk80aImIgKiyYEFmSlIoiTS9tyST_AFumNYiUwySA/viewform |

## Felépítés

```text
terraform/
  provider.tf      azurerm, azuread, helm, time provider; azurerm backend
  common.tf        közös változók, névkonvenció, workspace_guard
  aks.tf           AKS, platform-admins csoport, szerepkörök
  dns.tf           gyermekzóna és NS delegálás
  argocd.tf        Argo CD (Helm), Entra ID alkalmazás és federated credential, projektek
  external-dns.tf  ExternalDNS identity, federated credential, jogok, Application
  ingress.tf       Traefik Application
  cert-manager.tf  cert-manager és ClusterIssuer Application
  demo-app.tf      colors-demo-app Application (product projekt)
  outputs.tf
  modules/argocd-app/  egy Application a bedag/raw charttal: AutoSync, finalizer, retry
envs/<env>.tfvars  környezetenkénti bemenetek
.github/           pipeline, lebontó workflow, pull request sablon
scripts/           egyszeri beállítások, helyi futtatás, segédscript
```

## Hogyan működik

- **Workspace-ek.** A backend kulcsa fix (`project-x.tfstate`), a környezeteket workspace választja el, a state így blobonként külön van (`project-x.tfstateenv:sbx`, `project-x.tfstateenv:dev`). A `workspace_guard` megállítja a plant, ha a workspace és a tfvars nem ugyanarra a környezetre vonatkozik.
- **Hitelesítés.** A pipeline a `github-repos` managed identityvel jelentkezik be (`course-baseline` RG), workload identity federationnel, titok nélkül. Joga: Owner az előfizetésen, Storage Blob Data Contributor a state-en, Groups Administrator, Directory Readers és Application Developer az Entra ID-ban.
- **Argo CD.** Minden Application ugyanazzal a modullal készül (`modules/argocd-app`), így mindegyiken ugyanaz a projekt-hozzárendelés, AutoSync (prune, selfHeal), retry és finalizer. Terraform-szinten mind függ az Argo CD-től és a projektektől, a colors a platform appoktól is, így lebontáskor a sorrend is helyes.
- **Belépés az Argo CD-be.** Entra ID, OIDC-vel. Az `argocd-server` workload identityvel kapja a tokent, a jogot a `platform-admins` csoport adja (`role:admin`). A helyi admin fiók ki van kapcsolva.
- **Pull request.** Minden környezetre lefut az `fmt`, a `validate` és a `plan`. Az eredményeket a `Terraform Plan` check összesíti, ez a merge feltétele.
- **Main.** Merge után újra lefut a plan, és az apply pontosan ezt a mentett plant hajtja végre. Utána a pipeline megvárja, hogy minden Application `Synced` és `Healthy` legyen, és HTTPS-en lekéri az Argo CD-t és a colors appot.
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
