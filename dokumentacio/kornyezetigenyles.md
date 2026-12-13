# Környezetigénylés – project-x

5. heti állapot: a környezeteket továbbra is a GitHub Actions pipeline hozza létre Terraformmal, de a Kubernetesen belüli komponenseket már az Argo CD telepíti és tartja karban. Egy környezet igénylése továbbra is egy pull request.

**Igénylő űrlap:** https://docs.google.com/forms/d/e/1FAIpQLSc3HI1KEyk80aImIgKiyYEFmSlIoiTS9tyST_AFumNYiUwySA/viewform

## Mi változott az előző héthez képest

- Minden környezetbe telepítek egy Argo CD-t (Helm release a Terraformból). Ez az egyetlen komponens, amit a Terraform közvetlenül Helmmel telepít.
- A Traefik, az ExternalDNS, a cert-manager, a ClusterIssuer és a colors-demo-app Argo CD Application lett. Az Application leírót a Terraform hozza létre a bedag/raw charttal, a telepítést az Argo CD végzi, és folyamatosan összeveti a kívánt állapottal. Ha valaki kézzel átír valamit a klaszterben, az Argo CD visszaállítja (AutoSync, selfHeal, prune).
- Minden Applicationön finalizer van, így ha egy appot törlök, az Argo CD a telepített erőforrásait is letakarítja.
- Két Argo CD projekt van. A `platform` projektbe kerül a közös infrastruktúra (Traefik, ExternalDNS, cert-manager, ClusterIssuer), ez klaszterszintű erőforrásokat is létrehozhat. A `product` projekt a fejlesztők alkalmazásaié: a platform namespace-eibe nem telepíthet, klaszterszintű erőforrásból csak namespace-t hozhat létre, és csak az `oci://docker.io/ecklm/*` forrásból dolgozhat. A colors-demo-app ide került.
- Minden Application Terraform-szinten is függ az Argo CD-től és a projektektől, a colors pedig a platform appoktól. Lebontáskor ezért a sorrend fordított: előbb a colors törlődik (az ExternalDNS közben kitakarítja a rekordját), utána a platform appok, a projektek, végül az Argo CD.
- Az Argo CD-be Entra ID-val lehet belépni. Admin jelszót nem használok, a helyi admin fiók ki van kapcsolva. Jogot a környezet `platform-admins` csoportja kap (`role:admin`), aki nem tagja, az belép, de nem lát semmit. Client secret sincs: az `argocd-server` workload identityvel igazolja magát az Entra ID felé, ugyanúgy, mint az ExternalDNS.
- A pipeline az apply után megvárja, hogy minden Application `Synced` és `Healthy` legyen, és HTTPS-en lekéri az Argo CD-t és a colors appot. Így a zöld pipeline működő környezetet jelent, nem csak azt, hogy a Terraform lefutott.
- A pipeline identitása kapott egy új Entra ID szerepkört (Application Developer), mert környezetenként létrehoz egy app registrationt az Argo CD belépéséhez.

## Mit csinál a fejlesztő

1. Kitölti az igénylő űrlapot.
2. Ha szeretné, maga is megnyithatja a pull requestet: lemásolja az `envs/_sablon.tfvars.example` fájlt `envs/<env>.tfvars` néven, kitölti az űrlap alapján, és pull requestet nyit. Ha ezt nem vállalja, megcsinálom én.
3. A pull requestben megnézi a planben, hogy azt kapja-e, amit kért.
4. Merge után a pipeline létrehozza a környezetet. Az átadás után az Argo CD felületére Entra ID-val lép be (`https://argocd.project-x.<env>.glitch739.az.cubix-pe.hu`, „Log in via Entra ID”). Az első belépéskor az Entra ID engedélyt kér az alkalmazáshoz, ezt el kell fogadni.
5. A klaszterhez is Entra ID-val csatlakozik:

   ```bash
   az aks get-credentials -g project-x-dev-aks -n project-x-dev
   kubelogin convert-kubeconfig -l azurecli
   ```

6. Az alkalmazását Argo CD Applicationként telepíti a `product` projektbe. Az Ingress hostja a környezet zónájába esik, és megkapja a `cert-manager.io/cluster-issuer: letsencrypt` annotációt. A DNS-rekordot és a tanúsítványt a platform intézi.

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

Ha a plan zöld és rendben van, merge-elem. A ruleset miatt csak akkor tudom, ha a branch naprakész a mainhez képest, különben előbb frissítenem kell. A mainen a pipeline újra plant futtat, és az apply pontosan azt hajtja végre. Egy új környezet így áll fel:

1. resource groupok (`project-x-<env>-aks`, `project-x-<env>-dns`), AKS, platform-admins csoport és szerepkörök;
2. DNS gyermekzóna és NS delegálás a `glitch739.az.cubix-pe.hu` zónában;
3. ExternalDNS identity, federated credential és jogok;
4. az Argo CD Entra ID alkalmazása (app registration) és a federated credentialje az `argocd-server` ServiceAccountra;
5. 3 perc várakozás, amíg a szerepkörök életbe lépnek;
6. Argo CD (Helm release), utána a `platform` és a `product` projekt;
7. az Applicationök: Traefik, ExternalDNS, cert-manager, majd a ClusterIssuer, végül a colors. Ezeket innentől az Argo CD telepíti;
8. ellenőrzés: minden app `Synced` és `Healthy`, az Argo CD és a colors HTTPS-en `200`-at ad.

A pipeline identitása a csoport mellett közvetlenül is megkapja a klaszteradmin jogot. Ez tudatos kivétel a „csak csoport kap jogot” elvem alól: egy friss csoporttagság percekig nem érvényesül, a pipeline viszont ugyanabban a futásban már telepíteni akar a klaszterre.

### Ellenőrzés

Az apply összefoglalójában ott az Applicationök állapota és a két URL. Ezen felül:

```bash
./scripts/list.sh dev
```

Akkor jó, ha minden pod `Running`, minden Application `Synced` és `Healthy`, a ClusterIssuer `True`, a gyermekzónában megvan az `argocd` és a `colors` A rekord, és mindkét `curl` `200`-at ad. Az Argo CD felületén is megnézem, hogy Entra ID-val be tudok lépni, és látom az összes appot.

### Átadás

Felveszem a fejlesztőket a platformadminok közé (`additional_platform_admin_object_ids` a tfvarsban, ez is pull request), és elküldöm:

```text
Környezet:   project-x-dev
Klaszter:    project-x-dev (project-x-dev-aks, swedencentral)
DNS-zóna:    project-x.dev.glitch739.az.cubix-pe.hu
Argo CD:     https://argocd.project-x.dev.glitch739.az.cubix-pe.hu (Entra ID belépés)
             az alkalmazások a product projektbe kerüljenek
Hozzáférés:  Entra csoport: project-x-dev-platform-admins
             az aks get-credentials -g project-x-dev-aks -n project-x-dev
             kubelogin convert-kubeconfig -l azurecli
TLS:         Ingress annotáció: cert-manager.io/cluster-issuer: letsencrypt
Lejárat:     a tfvars expires értéke
```

### Módosítás

Minden változtatás (méret, lejárat, új admin, egy komponens verziója) ugyanígy megy: pull request, plan, merge, apply. A komponensek verzióját és values-át a Terraformban, az Application leírójában írom át, az Argo CD ebből szinkronizál.

### Megszüntetés

1. Az Actions fülön kézzel elindítom a **Terraform destroy** workflow-t, megadom a környezet nevét, és megerősítésként még egyszer beírom. A sorrendet a Terraform függőségei adják, a finalizerek miatt az Argo CD a telepített erőforrásokat is törli.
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
| Entra alkalmazás | `project-x-sbx-argocd` | `project-x-dev-argocd` |
| Argo CD | https://argocd.project-x.sbx.glitch739.az.cubix-pe.hu | https://argocd.project-x.dev.glitch739.az.cubix-pe.hu |
| Alkalmazás | https://colors.project-x.sbx.glitch739.az.cubix-pe.hu | https://colors.project-x.dev.glitch739.az.cubix-pe.hu |

## Argo CD Applicationök

| Application | Projekt | Namespace | Forrás | Verzió |
|---|---|---|---|---|
| `traefik` | platform | `ingress-controller` | `https://traefik.github.io/charts` | 41.2.0 |
| `external-dns` | platform | `external-dns` | `https://kubernetes-sigs.github.io/external-dns/` | 1.24.0 |
| `cert-manager` | platform | `cert-manager` | `https://charts.jetstack.io` | v1.21.3 |
| `cluster-issuer` | platform | `cert-manager` | `https://bedag.github.io/helm-charts` (raw) | 2.0.2 |
| `colors` | product | `colors` | `oci://docker.io/ecklm/colors-demo-app` | 1.1.0 |

Mindegyiken AutoSync (prune, selfHeal), retry és `resources-finalizer.argocd.argoproj.io` finalizer van. A cert-manager webhookjain `ignoreDifferences` van, mert az AKS utólag kiegészíti a namespaceSelectorukat, és ez nélküle folyamatos eltérésnek látszana.

## Közös erőforrások

| Erőforrás | Hol | Szerep |
|---|---|---|
| `glitch739.az.cubix-pe.hu` | `course-baseline` | szülőzóna |
| `platencbglitch739` / `tfstate` | `course-baseline` | Terraform state, workspace-enként külön blob |
| `github-repos` | `course-baseline` | a pipeline managed identityje |

A `github-repos` federated credentialjei a repó main ágára és a pull requestekre szólnak, így más repóból vagy branch-ről nem lehet a nevében bejelentkezni. Az Entra ID-ban Groups Administrator, Directory Readers és Application Developer szerepköre van.
