# Cubix Platform Engineering – project-x

**3. hét – Infrastructure as Code** (`week3-iac` tag)

Ezen a héten az eddig CLI-ből felhúzott infrastruktúrát átírtam Terraformra. A sandbox (`sbx`) és a dev környezetet ugyanaz a kód hozza létre: a resource groupokat, az AKS-t (Entra ID + Azure RBAC, helyi fiók nélkül), a platform-admins csoportot a szerepkörökkel, a DNS gyermekzónát a delegálással, és az ExternalDNS managed identityjét a federated credentiallel. A Kubernetesen belüli részt (Traefik, ExternalDNS, cert-manager, colors-demo-app) a feladat szerint kézzel, Helmmel telepítem, erre írtam egy külön scriptet.

## Mit hol találsz

| Mi | Hol |
|---|---|
| Környezetigénylési leírás | [`dokumentacio/kornyezetigenyles.md`](dokumentacio/kornyezetigenyles.md) |
| Terraform-kód (közös a két környezetnek) | [`terraform/`](terraform/) |
| Környezetenkénti beállítások | [`envs/sbx/`](envs/sbx/), [`envs/dev/`](envs/dev/) |
| State – sandbox / dev | [`envs/sbx/state/`](envs/sbx/state/), [`envs/dev/state/`](envs/dev/state/) |
| Az oktatói segédscript, változtatás nélkül | [`segedscript/3-iac-7-homework.sh`](segedscript/3-iac-7-homework.sh) |
| A frissített segédscriptem | [`scripts/list.sh`](scripts/list.sh) |
| A segédscript kimenetei | [`kimenetek/`](kimenetek/) |
| Igénylő űrlap | https://docs.google.com/forms/d/e/1FAIpQLSc3HI1KEyk80aImIgKiyYEFmSlIoiTS9tyST_AFumNYiUwySA/viewform |

## Felépítés

```text
terraform/        a két környezet közös kódja
  provider.tf     providerek és az azurerm backend
  common.tf       közös változók, névkonvenció, tagek
  aks.tf          AKS resource group, klaszter, platform-admins csoport, szerepkörök
  dns.tf          DNS resource group, gyermekzóna, NS delegálás a glitch739 zónába
  externaldns.tf  az ExternalDNS identityje, federated credential, jogok, Helm-fájlok
  outputs.tf      a kézi Kubernetes-lépéshez szükséges kimenetek
envs/<env>/       backend.hcl (state kulcs), terraform.tfvars, state/ (pillanatkép)
k8s/              ClusterIssuer; a generated/<env>/ alá a Terraform írja a Helm-fájlokat
scripts/          bootstrap-state, up, k8s-setup, list, publish, down
segedscript/      az oktatói segédscript
kimenetek/        a segédscript kimenetei
forms/            az igénylő űrlapot létrehozó Apps Script
```

A kódot nem duplikáltam a két környezetre. Egy közös `terraform/` mappám van, a környezetek közti különbség csak az `envs/<env>/` alatt van: a state kulcsa és a `terraform.tfvars`. Új környezethez így elég egy új mappa az `envs/` alatt.

A state-et az oktató megoldásához hasonlóan Azure Storage-ban tárolom (`course-baseline` / `platencbglitch739` / `tfstate`), környezetenként külön kulccsal (`project-x-sbx.tfstate`, `project-x-dev.tfstate`). A storage accountot nem Terraformmal hozom létre, mert abban él a state; erre van a `bootstrap-state.sh`. A repóba létrehozáskor egy pillanatkép kerül a state-ről és a `terraform state list` kimenetéről.

## Használat

Ami kell hozzá: `az` (bejelentkezve), `terraform` (>= 1.4), `kubectl`, `kubelogin`, `helm`.

```bash
./scripts/bootstrap-state.sh   # egyszer: a state tárolója
./scripts/up.sh sbx            # terraform apply, kézi K8s rész, state-pillanatkép, kimenetek
./scripts/up.sh dev
./scripts/publish.sh           # commit, push, week3-iac tag

./scripts/down.sh sbx          # ha már nem kell
./scripts/down.sh dev
```

Ha lépésenként szeretném futtatni:

```bash
terraform -chdir=terraform init -reconfigure -backend-config=../envs/sbx/backend.hcl
terraform -chdir=terraform plan  -var-file=../envs/sbx/terraform.tfvars
terraform -chdir=terraform apply -var-file=../envs/sbx/terraform.tfvars
./scripts/k8s-setup.sh sbx
```

Az `up.sh` az apply után egyszer újra bejelentkeztet az Azure-ba. Erre azért van szükség, mert a Terraform új Entra csoportot hoz létre, és az új csoporttagság csak friss tokenben jelenik meg. Enélkül nem kapnék hozzáférést a klaszterhez.
