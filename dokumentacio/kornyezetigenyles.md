# Környezetigénylés – project-x

4. heti állapot: a környezeteket a GitHub Actions pipeline hozza létre Terraformmal, a Kubernetesen belüli részekkel együtt. Egy környezet igénylése egy pull request.

**Igénylő űrlap:** https://docs.google.com/forms/d/e/1FAIpQLSc3HI1KEyk80aImIgKiyYEFmSlIoiTS9tyST_AFumNYiUwySA/viewform

## Mi változott az előző héthez képest

- A Terraformot már nem a saját gépemről futtatom, hanem GitHub Actionsből. A pipeline a `github-repos` managed identityvel jelentkezik be az Azure-ba, workload identity federationnel, tehát a repóban nincs jelszó vagy kulcs.
- A Kubernetesen belüli rész (Traefik, ExternalDNS, cert-manager a ClusterIssuerrel, colors-demo-app) is Terraformból települ, a Helm providerrel. A kézi `k8s-setup.sh`-t kivettem.
- A környezeteket Terraform workspace választja el. A korábbi `envs/<env>/backend.hcl` helyett egy fix backend kulcsom van, és környezetenként egy `envs/<env>.tfvars` fájl. A `workspace_guard` nem engedi, hogy egy környezet változóival a másik workspace-ében fusson a plan.
- A main ágra csak pull requesttel lehet bejutni. A pull requestben lefut a `fmt`, a `validate` és a `plan`, ezek nélkül nem lehet merge-elni, és csak naprakész branch-et lehet merge-elni.

## Mit csinál a fejlesztő

1. Kitölti az igénylő űrlapot.
2. Ha szeretné, maga is megnyithatja a pull requestet: lemásolja az `envs/_sablon.tfvars.example` fájlt `envs/<env>.tfvars` néven, kitölti az űrlap alapján, és pull requestet nyit. Ha ezt nem vállalja, megcsinálom én.
3. A pull requestben megnézi a planben, hogy azt kapja-e, amit kért.
4. Merge után a pipeline létrehozza a környezetet. Az átadás után Entra ID-val csatlakozik:

   ```bash
   az aks get-credentials -g project-x-dev-aks -n project-x-dev
   kubelogin convert-kubeconfig -l azurecli
   ```

5. Az alkalmazását Helmmel telepíti, az Ingress hostja a környezet zónájába esik, és megkapja a `cert-manager.io/cluster-issuer: letsencrypt` annotációt. A DNS-rekordot és a tanúsítványt a platform intézi.

## Mit csinálok én, platformmérnökként

### Az igény ellenőrzése

Az igények a form mögötti Google Sheetbe jönnek. Megnézem, hogy a környezet neve szabad-e (nincs még ilyen `envs/<env>.tfvars`), a kért méret belefér-e, és van-e kvóta a régióban (`Standard_D2as_v5`, környezetenként 2 vCPU a DASv5 családból).

### A pull request

Ha a fejlesztő nem nyitotta meg, megnyitom én:

```bash
git switch -c igenyles/project-x-dev
cp envs/_sablon.tfvars.example envs/dev.tfvars
# kitöltöm az űrlap alapján
git add envs/dev.tfvars
git commit -m "Környezetigénylés: project-x dev"
git push -u origin igenyles/project-x-dev
gh pr create --fill
```

A pull request sablonjába beírom, ki kérte, mire és meddig. A pipeline lefuttatja a plant minden környezetre. Az új környezetnél csak létrehozást várok, a meglévőknél `No changes`-t.

### Merge és létrehozás

Ha a plan zöld és rendben van, merge-elem. A ruleset miatt csak akkor tudom, ha a branch naprakész a mainhez képest, különben előbb frissítenem kell. A mainen a pipeline újra plant futtat, és az apply pontosan azt hajtja végre. Egy új környezet kb. 15 perc:

1. resource groupok (`project-x-<env>-aks`, `project-x-<env>-dns`), AKS, platform-admins csoport és szerepkörök;
2. DNS gyermekzóna és NS delegálás a `glitch739.az.cubix-pe.hu` zónában;
3. ExternalDNS identity, federated credential és jogok;
4. 3 perc várakozás, amíg a szerepkörök életbe lépnek;
5. Traefik, ExternalDNS, cert-manager, ClusterIssuer és colors-demo-app Helmmel.

A pipeline identitása a csoport mellett közvetlenül is megkapja a klaszteradmin jogot. Ez tudatos kivétel a „csak csoport kap jogot” elvem alól: egy friss csoporttagság percekig nem érvényesül, a pipeline viszont ugyanabban a futásban már telepíteni akar a klaszterre.

### Ellenőrzés

Az apply összefoglalójában ott a környezet URL-je. Ezen felül:

```bash
./scripts/list.sh dev
```

Akkor jó, ha minden pod `Running`, a ClusterIssuer `True`, a gyermekzónában megvan a `colors` A rekord, és a `curl` `200`-at ad.

### Átadás

Felveszem a fejlesztőket a platformadminok közé (`additional_platform_admin_object_ids` a tfvarsban, ez is pull request), és elküldöm:

```text
Környezet:   project-x-dev
Klaszter:    project-x-dev (project-x-dev-aks, swedencentral)
DNS-zóna:    project-x.dev.glitch739.az.cubix-pe.hu
Hozzáférés:  Entra csoport: project-x-dev-platform-admins
             az aks get-credentials -g project-x-dev-aks -n project-x-dev
             kubelogin convert-kubeconfig -l azurecli
TLS:         Ingress annotáció: cert-manager.io/cluster-issuer: letsencrypt
Lejárat:     a tfvars expires értéke
```

### Módosítás

Minden változtatás (méret, lejárat, új admin) ugyanígy megy: pull request a tfvars fájlon, plan, merge, apply.

### Megszüntetés

1. Az Actions fülön kézzel elindítom a **Terraform destroy** workflow-t, megadom a környezet nevét, és megerősítésként még egyszer beírom. Előbb az alkalmazást veszi le, hogy az ExternalDNS kitakarítsa a rekordjait, utána bont le mindent.
2. Pull requestben törlöm az `envs/<env>.tfvars` fájlt, különben a következő merge újra létrehozná a környezetet.

A közös `course-baseline` RG-hez, a `glitch739.az.cubix-pe.hu` zónához és a state storage accounthoz a destroy nem nyúl.

## Környezetek

| | Sandbox | Dev |
|---|---|---|
| tfvars / workspace | `envs/sbx.tfvars` / `sbx` | `envs/dev.tfvars` / `dev` |
| Klaszter | `project-x-sbx` | `project-x-dev` |
| Régió | `swedencentral` | `swedencentral` |
| Node pool | 1 × `Standard_D2as_v5` | 1 × `Standard_D2as_v5` |
| Resource groupok | `project-x-sbx-aks`, `-aks-nodes`, `-dns` | `project-x-dev-aks`, `-aks-nodes`, `-dns` |
| Entra csoport | `project-x-sbx-platform-admins` | `project-x-dev-platform-admins` |
| Alkalmazás | https://colors.project-x.sbx.glitch739.az.cubix-pe.hu | https://colors.project-x.dev.glitch739.az.cubix-pe.hu |

## Közös erőforrások

| Erőforrás | Hol | Szerep |
|---|---|---|
| `glitch739.az.cubix-pe.hu` | `course-baseline` | szülőzóna |
| `platencbglitch739` / `tfstate` | `course-baseline` | Terraform state, workspace-enként külön blob |
| `github-repos` | `course-baseline` | a pipeline managed identityje |

A `github-repos` federated credentialjei a repó main ágára és a pull requestekre szólnak, így más repóból vagy branch-ről nem lehet a nevében bejelentkezni.
