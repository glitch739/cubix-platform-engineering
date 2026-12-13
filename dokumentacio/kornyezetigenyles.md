# Környezetigénylés – project-x

3. heti állapot: az infrastruktúrát Terraformmal hozom létre, a Kubernetesen belüli részt kézzel, Helmmel telepítem.

**Igénylő űrlap:** https://docs.google.com/forms/d/e/1FAIpQLSc3HI1KEyk80aImIgKiyYEFmSlIoiTS9tyST_AFumNYiUwySA/viewform

## Mi változott az előző héthez képest

Az előző héten egy CLI-s scripttel (`az` parancsokkal) építettem fel a környezeteket. Ezt most lecseréltem Terraformra:

- Az Azure- és Entra ID-erőforrásokat a `terraform/` mappában lévő kód írja le. Egy közös kódom van a két környezetre, a különbség csak az `envs/sbx/` és `envs/dev/` alatt van (state kulcs és `terraform.tfvars`).
- A state Azure Storage-ban van (`course-baseline` / `platencbglitch739` / `tfstate`), környezetenként külön kulccsal. A repóba létrehozáskor egy pillanatkép kerül: `envs/<env>/state/`.
- A Kubernetes-rész (Traefik, ExternalDNS, cert-manager, colors-demo-app) a feladat szerint kézi maradt. Ezt a `scripts/k8s-setup.sh` csinálja meg, a Terraform kimeneteiből.
- Az Entra csoport neve a tananyag sablonja szerint `project-x-<env>-platform-admins` lett (korábban `-aks-admins` volt).
- A segédscriptet (`scripts/list.sh`) frissítettem az oktatói segédscript alapján, a végén a `terraform state list` és egy `curl` hívás is benne van.

## Mit csinál a fejlesztő

1. Kitölti az igénylő űrlapot. A legfontosabb mezők: a projekt rövid neve (pl. `project-x`), a környezet típusa (`dev` vagy `sandbox`), mire kell a környezet, a várható méret és a használat időtartama.
2. Megvárja, amíg jelentkezem az átadó üzenettel.
3. Az átadás után Entra ID-val csatlakozik a klaszterhez:

   ```bash
   az aks get-credentials -g project-x-dev-aks -n project-x-dev
   kubelogin convert-kubeconfig -l azurecli
   kubectl get nodes
   ```

4. Az alkalmazását Helmmel telepíti. Az Ingress hostja a környezet zónájába essen, és kapja meg a cert-manager annotációt:

   ```bash
   helm upgrade --install \
     --namespace=colors --create-namespace \
     colors \
     oci://docker.io/ecklm/colors-demo-app \
     --set ingress.host=colors.project-x.dev.glitch739.az.cubix-pe.hu \
     --set ingress.annotations."cert-manager\.io/cluster-issuer"=letsencrypt
   ```

   A DNS-rekordot és a tanúsítványt nem kell kérnie, azt az ExternalDNS és a cert-manager pár perc alatt elintézi.

5. Ha már nincs szüksége a környezetre, vagy hosszabbítani kell, szól nekem.

## Mit csinálok én, platformmérnökként

### Az igény ellenőrzése

Az igények a form mögötti Google Sheetbe jönnek. Megnézem, hogy a projektnév és a környezet kombinációja szabad-e (`az group list -o table`), a kért méret belefér-e, és hogy a régióban van-e elég kvóta. Az AKS node-ok `Standard_D2as_v5` méretűek, ehhez a DASv5 családra környezetenként 2 vCPU kvóta kell.

### Új környezet felvétele

Egy új környezethez csak egy új mappát hozok létre az `envs/` alatt, a meglévő mintájára:

```text
envs/<env>/backend.hcl         key = "project-x-<env>.tfstate"
envs/<env>/terraform.tfvars    project_name, env_name, location, expires
```

Az `expires` értékét az űrlap időtartamából számolom, ez tagként minden erőforrásra rákerül.

### Létrehozás

```bash
./scripts/up.sh dev
```

Ez sorban:

1. `terraform init` a környezet state kulcsával, majd `terraform plan`. A tervet átnézem, és csak jóváhagyás után fut az `apply`.
2. A Terraform létrehozza:
   - a `project-x-dev-aks` és `project-x-dev-dns` resource groupot,
   - az AKS klasztert (a node-ok a `project-x-dev-aks-nodes` RG-be kerülnek), Entra ID-val, Azure RBAC-kal, helyi fiók nélkül, OIDC issuerrel és workload identityvel,
   - a `project-x-dev-platform-admins` csoportot, a tagságomat és a két klaszterszerepkört (RBAC Cluster Admin, Cluster User Role),
   - a `project-x.dev.glitch739.az.cubix-pe.hu` gyermekzónát és az NS delegálást a `glitch739.az.cubix-pe.hu` zónában,
   - az ExternalDNS managed identityjét, a federated credentialt és a jogait (DNS Zone Contributor a gyermekzónán, Reader a DNS RG-n),
   - a kézi Helm-lépéshez szükséges fájlokat (`k8s/generated/dev/`).
3. Újra bejelentkezem az Azure-ba. Erre azért van szükség, mert a Terraform új csoportot hozott létre, és a tagság csak friss tokenben látszik.
4. A `k8s-setup.sh` feltelepíti a Traefiket, az ExternalDNS-t, a cert-managert a `letsencrypt` ClusterIssuerrel és a colors-demo-app-ot.
5. Elmentem a state pillanatképét és a segédscript kimenetét.

### A működés ellenőrzése

```bash
./scripts/list.sh dev
```

Akkor vagyok elégedett, ha minden pod `Running`, a ClusterIssuer `True`, a gyermekzónában megvan az ExternalDNS által létrehozott `colors` A rekord, és a `curl` `200`-at ad.

### Átadás

Felveszem a fejlesztőket a `project-x-dev-platform-admins` csoportba (Terraformban az `additional_platform_admin_object_ids` változóval), és elküldöm:

```text
Környezet:   project-x-dev
Klaszter:    project-x-dev (project-x-dev-aks, swedencentral)
DNS-zóna:    project-x.dev.glitch739.az.cubix-pe.hu
Hozzáférés:  Entra csoport: project-x-dev-platform-admins
             az aks get-credentials -g project-x-dev-aks -n project-x-dev
             kubelogin convert-kubeconfig -l azurecli
TLS:         Ingress annotáció: cert-manager.io/cluster-issuer: letsencrypt
Lejárat:     az űrlapon megadott időtartam vége
```

### Megszüntetés

```bash
./scripts/down.sh dev
```

Előbb leveszem az alkalmazást, hogy az ExternalDNS kitakarítsa a rekordjait, utána `terraform destroy`. Mivel minden a környezet saját resource groupjaiban van, semmi nem marad utána. A közös `course-baseline` RG-hez és a `glitch739.az.cubix-pe.hu` zónához a destroy nem nyúl, mert azokat nem ez a kód kezeli (a szülőzónát csak `data` forrásként olvasom).

## Környezetek

| | Sandbox | Dev |
|---|---|---|
| Klaszter | `project-x-sbx` | `project-x-dev` |
| Régió | `swedencentral` | `swedencentral` |
| Node pool | `system`, 1 × `Standard_D2as_v5` | `system`, 1 × `Standard_D2as_v5` |
| Kubernetes | 1.36.6 | 1.36.6 |
| Resource groupok | `project-x-sbx-aks`, `project-x-sbx-aks-nodes`, `project-x-sbx-dns` | `project-x-dev-aks`, `project-x-dev-aks-nodes`, `project-x-dev-dns` |
| Entra csoport | `project-x-sbx-platform-admins` | `project-x-dev-platform-admins` |
| ExternalDNS identity | `project-x-sbx-externaldns` | `project-x-dev-externaldns` |
| Terraform state | `project-x-sbx.tfstate` | `project-x-dev.tfstate` |
| Alkalmazás | https://colors.project-x.sbx.glitch739.az.cubix-pe.hu | https://colors.project-x.dev.glitch739.az.cubix-pe.hu |

## Azure-erőforrások

Egy RG-be az kerül, aminek közös az életciklusa. Így egy környezet törlése egyszerű, és a közös dolgokhoz nem nyúlok.

| Resource group | Mi van benne | Ki kezeli |
|---|---|---|
| `course-baseline` | `glitch739.az.cubix-pe.hu` zóna, `platencbglitch739` storage account (state) | kézzel, nem törlöm |
| `project-x-<env>-aks` | AKS klaszter, `project-x-<env>-externaldns` identity | Terraform |
| `project-x-<env>-aks-nodes` | VNet, VM scale set, load balancer, publikus IP-k, agentpool identity | az AKS |
| `project-x-<env>-dns` | `project-x.<env>.glitch739.az.cubix-pe.hu` zóna | Terraform |

A pontos listák a lenti kimenetekben vannak.

## DNS-nevek

| Név | Típus | Zóna | Ki hozta létre |
|---|---|---|---|
| `project-x.sbx` | NS | `glitch739.az.cubix-pe.hu` | Terraform |
| `project-x.dev` | NS | `glitch739.az.cubix-pe.hu` | Terraform |
| `colors.project-x.sbx.glitch739.az.cubix-pe.hu` | A | `project-x.sbx.glitch739.az.cubix-pe.hu` | ExternalDNS |
| `a-colors.project-x.sbx.glitch739.az.cubix-pe.hu` | TXT | `project-x.sbx.glitch739.az.cubix-pe.hu` | ExternalDNS (tulajdonjog-jelölés) |
| `colors.project-x.dev.glitch739.az.cubix-pe.hu` | A | `project-x.dev.glitch739.az.cubix-pe.hu` | ExternalDNS |
| `a-colors.project-x.dev.glitch739.az.cubix-pe.hu` | TXT | `project-x.dev.glitch739.az.cubix-pe.hu` | ExternalDNS (tulajdonjog-jelölés) |

## Kimenetek

A `./scripts/list.sh <env>` kimenete változtatás nélkül. Benne van minden, amit az oktatói segédscript listáz: resource groupok, AKS, VNet, DNS-zónák és -rekordok, Kubernetes-erőforrások, identityk, federated credential, csoportok, szerepkörök, `terraform state list`, és a végén a `curl` hívás.

### Sandbox

```text
$ az group list -o table
Name                     Location       Status
-----------------------  -------------  ---------
course-baseline          westeurope     Succeeded
NetworkWatcherRG         swedencentral  Succeeded
project-x-sbx-aks        swedencentral  Succeeded
project-x-sbx-dns        swedencentral  Succeeded
project-x-sbx-aks-nodes  swedencentral  Succeeded

$ az aks list -o table
WARNING: The behavior of this command has been altered by the following extension: aks-preview
Name           Location       ResourceGroup      KubernetesVersion    CurrentKubernetesVersion    ProvisioningState    Fqdn
-------------  -------------  -----------------  -------------------  --------------------------  -------------------  --------------------------------------------------
project-x-sbx  swedencentral  project-x-sbx-aks  1.36                 1.36.6                      Succeeded            project-x-sbx-ak7sy2d1.hcp.swedencentral.azmk8s.io

$ az network vnet list --resource-group project-x-sbx-aks-nodes -o table
Name               ResourceGroup            Location       NumSubnets    Prefixes       DnsServers    DDOSProtection    VMProtection
-----------------  -----------------------  -------------  ------------  -------------  ------------  ----------------  --------------
aks-vnet-13749721  project-x-sbx-aks-nodes  swedencentral  3             10.224.0.0/12                False

$ az network dns zone list -o table
Location    MaxNumberOfRecordSets    Name                                    NumberOfRecordSets    ResourceGroup      ZoneType
----------  -----------------------  --------------------------------------  --------------------  -----------------  ----------
global      10000                    glitch739.az.cubix-pe.hu                3                     course-baseline    Public
global      10000                    project-x.sbx.glitch739.az.cubix-pe.hu  4                     project-x-sbx-dns  Public

$ az network dns record-set list --resource-group project-x-sbx-dns --zone-name project-x.sbx.glitch739.az.cubix-pe.hu -o table
TTL     Fqdn                                              Name      ProvisioningState    ResourceGroup
------  ------------------------------------------------  --------  -------------------  -----------------
172800  project-x.sbx.glitch739.az.cubix-pe.hu.           @         Succeeded            project-x-sbx-dns
3600    project-x.sbx.glitch739.az.cubix-pe.hu.           @         Succeeded            project-x-sbx-dns
300     a-colors.project-x.sbx.glitch739.az.cubix-pe.hu.  a-colors  Succeeded            project-x-sbx-dns
300     colors.project-x.sbx.glitch739.az.cubix-pe.hu.    colors    Succeeded            project-x-sbx-dns

$ kubectl --context project-x-sbx get -A pods,ingress,ClusterIssuer,secrets,namespace
NAMESPACE            NAME                                                       READY   STATUS    RESTARTS   AGE
cert-manager         pod/cert-manager-55bb6b47cf-jwtp2                          1/1     Running   0          105s
cert-manager         pod/cert-manager-cainjector-7c84589448-ssm72               1/1     Running   0          105s
cert-manager         pod/cert-manager-webhook-7949787cd9-w6tsj                  1/1     Running   0          105s
colors               pod/colors-colors-demo-app-5ffff85675-jc2xp                1/1     Running   0          71s
external-dns         pod/external-dns-558bb4fcf6-lvfz5                          1/1     Running   0          2m12s
ingress-controller   pod/traefik-5459f6f97f-957kk                               1/1     Running   0          2m37s
kube-system          pod/azure-cns-zpnrq                                        2/2     Running   0          8m28s
kube-system          pod/azure-ip-masq-agent-d2t5q                              1/1     Running   0          8m28s
kube-system          pod/azure-wi-webhook-controller-manager-7c8cdf5bb7-5pfhv   1/1     Running   0          8m53s
kube-system          pod/azure-wi-webhook-controller-manager-7c8cdf5bb7-d7jvq   1/1     Running   0          8m53s
kube-system          pod/cloud-node-manager-r46dx                               1/1     Running   0          8m28s
kube-system          pod/coredns-5bf45f87d-6pjv9                                1/1     Running   0          7m46s
kube-system          pod/coredns-5bf45f87d-k4jxm                                1/1     Running   0          8m53s
kube-system          pod/coredns-autoscaler-7467554f77-57xq5                    1/1     Running   0          8m53s
kube-system          pod/csi-azuredisk-node-l8fr2                               3/3     Running   0          8m28s
kube-system          pod/csi-azurefile-node-sjjqv                               4/4     Running   0          8m28s
kube-system          pod/konnectivity-agent-54fb869dc9-66bwm                    1/1     Running   0          7m48s
kube-system          pod/konnectivity-agent-54fb869dc9-rr7dw                    1/1     Running   0          8m50s
kube-system          pod/konnectivity-agent-autoscaler-55f64d9857-frw5v         1/1     Running   0          8m50s
kube-system          pod/kube-proxy-c249z                                       1/1     Running   0          8m27s
kube-system          pod/metrics-server-665ddcfb9-n8p97                         2/2     Running   0          7m37s
kube-system          pod/metrics-server-665ddcfb9-ttnph                         2/2     Running   0          7m37s

NAMESPACE   NAME                                               CLASS     HOSTS                                           ADDRESS         PORTS     AGE
colors      ingress.networking.k8s.io/colors-colors-demo-app   traefik   colors.project-x.sbx.glitch739.az.cubix-pe.hu   4.223.207.172   80, 443   71s

NAMESPACE   NAME                                        READY   AGE
            clusterissuer.cert-manager.io/letsencrypt   True    76s

NAMESPACE            NAME                                                            TYPE                            DATA   AGE
cert-manager         secret/cert-manager-webhook-ca                                  Opaque                          3      101s
cert-manager         secret/letsencrypt-account-key                                  Opaque                          1      76s
cert-manager         secret/sh.helm.release.v1.cert-manager.v1                       helm.sh/release.v1              1      109s
colors               secret/blue-tls                                                 kubernetes.io/tls               2      15s
colors               secret/sh.helm.release.v1.colors.v1                             helm.sh/release.v1              1      72s
external-dns         secret/external-dns-azure                                       Opaque                          1      2m18s
external-dns         secret/sh.helm.release.v1.external-dns.v1                       helm.sh/release.v1              1      2m15s
ingress-controller   secret/sh.helm.release.v1.traefik.v1                            helm.sh/release.v1              1      2m43s
kube-system          secret/azure-wi-webhook-server-cert                             Opaque                          3      10m
kube-system          secret/bootstrap-token-4ba4xc                                   bootstrap.kubernetes.io/token   4      10m
kube-system          secret/konnectivity-certs                                       Opaque                          3      8m51s
kube-system          secret/sh.helm.release.v1.aks-managed-overlay-upgrade-data.v6   helm.sh/release.v1              1      2m8s
kube-system          secret/sh.helm.release.v1.aks-managed-overlay-upgrade-data.v7   helm.sh/release.v1              1      5s
kube-system          secret/sh.helm.release.v1.aks-managed-workload-identity.v4      helm.sh/release.v1              1      3m46s
kube-system          secret/sh.helm.release.v1.aks-managed-workload-identity.v5      helm.sh/release.v1              1      99s

NAMESPACE   NAME                           STATUS   AGE
            namespace/cert-manager         Active   111s
            namespace/colors               Active   73s
            namespace/default              Active   11m
            namespace/external-dns         Active   2m20s
            namespace/ingress-controller   Active   2m45s
            namespace/kube-node-lease      Active   11m
            namespace/kube-public          Active   11m
            namespace/kube-system          Active   11m

$ az identity list -o table
ClientId                              IsolationScope    Location       Name                       PrincipalId                           ResourceGroup            TenantId
------------------------------------  ----------------  -------------  -------------------------  ------------------------------------  -----------------------  ------------------------------------
cc8ff5e2-1969-41c9-a1ff-1efe7d693bef  None              swedencentral  project-x-sbx-externaldns  8702311c-cf60-4b34-b0a6-eff51af6136f  project-x-sbx-aks        94e960cc-b395-462d-9e12-92ba6eb921eb
39fd130d-487f-40c5-8885-97e2159d4446  None              swedencentral  project-x-sbx-agentpool    154e75f6-9919-419e-a005-e5474f66e79b  project-x-sbx-aks-nodes  94e960cc-b395-462d-9e12-92ba6eb921eb

$ az identity federated-credential list --resource-group project-x-sbx-aks --identity-name project-x-sbx-externaldns -o table
Issuer                                                                                                                   Name          ResourceGroup      Subject
-----------------------------------------------------------------------------------------------------------------------  ------------  -----------------  -----------------------------------------------
https://swedencentral.oic.prod-aks.azure.com/94e960cc-b395-462d-9e12-92ba6eb921eb/67ea2535-bc33-43cc-869d-9274a9187550/  external-dns  project-x-sbx-aks  system:serviceaccount:external-dns:external-dns

$ az ad group list -o table
CreatedDateTime       Description                                  DisplayName                    IsAssignableToRole    MailEnabled    MailNickname    RenewedDateTime       SecurityEnabled    SecurityIdentifier
--------------------  -------------------------------------------  -----------------------------  --------------------  -------------  --------------  --------------------  -----------------  ---------------------------------------------------
2026-12-13T19:15:39Z  project-x-sbx AKS klaszter platformadminjai  project-x-sbx-platform-admins  False                 False          ba4f4356-d      2026-12-13T19:15:39Z  True               S-1-12-1-1433960691-1171736113-687105463-4200703431

$ az role assignment list --all -o table
Principal                                                               Role                                         Scope
----------------------------------------------------------------------  -------------------------------------------  ----------------------------------------------------------------------------------------------------------------------------------------------------------------
szilagyi.gabor739_gmail.com#EXT#@szilagyigabor739gmail.onmicrosoft.com  Owner                                        /subscriptions/a1e1352b-ea57-434e-8d3f-d8f9949664c5
szilagyi.gabor739_gmail.com#EXT#@szilagyigabor739gmail.onmicrosoft.com  Storage Blob Data Contributor                /subscriptions/a1e1352b-ea57-434e-8d3f-d8f9949664c5/resourceGroups/course-baseline/providers/Microsoft.Storage/storageAccounts/platencbglitch739
08dfff66-2f36-4cab-bf7e-e0a34af0473c                                    Contributor                                  /subscriptions/a1e1352b-ea57-434e-8d3f-d8f9949664c5/resourceGroups/project-x-sbx-aks-nodes
cc8ff5e2-1969-41c9-a1ff-1efe7d693bef                                    Reader                                       /subscriptions/a1e1352b-ea57-434e-8d3f-d8f9949664c5/resourceGroups/project-x-sbx-dns
cc8ff5e2-1969-41c9-a1ff-1efe7d693bef                                    DNS Zone Contributor                         /subscriptions/a1e1352b-ea57-434e-8d3f-d8f9949664c5/resourceGroups/project-x-sbx-dns/providers/Microsoft.Network/dnsZones/project-x.sbx.glitch739.az.cubix-pe.hu
project-x-sbx-platform-admins                                           Azure Kubernetes Service RBAC Cluster Admin  /subscriptions/a1e1352b-ea57-434e-8d3f-d8f9949664c5/resourceGroups/project-x-sbx-aks/providers/Microsoft.ContainerService/managedClusters/project-x-sbx
project-x-sbx-platform-admins                                           Azure Kubernetes Service Cluster User Role   /subscriptions/a1e1352b-ea57-434e-8d3f-d8f9949664c5/resourceGroups/project-x-sbx-aks/providers/Microsoft.ContainerService/managedClusters/project-x-sbx

$ terraform -chdir=/Users/geladmin/projects/cubix-platform-engineering/terraform state list
data.azurerm_client_config.current
data.azurerm_dns_zone.parent
azuread_group.platform_admins
azuread_group_member.platform_admins["851a3167-429a-4b72-8cb4-a4118ce1f37f"]
azurerm_dns_ns_record.delegation
azurerm_dns_zone.env
azurerm_federated_identity_credential.external_dns
azurerm_kubernetes_cluster.aks
azurerm_resource_group.aks
azurerm_resource_group.dns
azurerm_role_assignment.external_dns_rg_reader
azurerm_role_assignment.external_dns_zone_contributor
azurerm_role_assignment.kube_admin
azurerm_role_assignment.kube_user
azurerm_user_assigned_identity.external_dns
local_file.external_dns_azure_json
local_file.external_dns_values

$ curl -sSI https://colors.project-x.sbx.glitch739.az.cubix-pe.hu
HTTP/2 200 
accept-ranges: bytes
content-type: text/html; charset=utf-8
date: Sun, 13 Dec 2026 19:28:44 GMT
last-modified: Sat, 11 Dec 2021 00:39:55 GMT
content-length: 1395
```

### Dev

```text
$ az group list -o table
Name                     Location       Status
-----------------------  -------------  ---------
course-baseline          westeurope     Succeeded
NetworkWatcherRG         swedencentral  Succeeded
project-x-sbx-aks        swedencentral  Succeeded
project-x-sbx-dns        swedencentral  Succeeded
project-x-sbx-aks-nodes  swedencentral  Succeeded
project-x-dev-aks        swedencentral  Succeeded
project-x-dev-dns        swedencentral  Succeeded
project-x-dev-aks-nodes  swedencentral  Succeeded

$ az aks list -o table
WARNING: The behavior of this command has been altered by the following extension: aks-preview
Name           Location       ResourceGroup      KubernetesVersion    CurrentKubernetesVersion    ProvisioningState    Fqdn
-------------  -------------  -----------------  -------------------  --------------------------  -------------------  --------------------------------------------------
project-x-sbx  swedencentral  project-x-sbx-aks  1.36                 1.36.6                      Succeeded            project-x-sbx-ak7sy2d1.hcp.swedencentral.azmk8s.io
project-x-dev  swedencentral  project-x-dev-aks  1.36                 1.36.6                      Succeeded            project-x-dev-0c2gn902.hcp.swedencentral.azmk8s.io

$ az network vnet list --resource-group project-x-dev-aks-nodes -o table
Name               ResourceGroup            Location       NumSubnets    Prefixes       DnsServers    DDOSProtection    VMProtection
-----------------  -----------------------  -------------  ------------  -------------  ------------  ----------------  --------------
aks-vnet-14729447  project-x-dev-aks-nodes  swedencentral  3             10.224.0.0/12                False

$ az network dns zone list -o table
Location    MaxNumberOfRecordSets    Name                                    NumberOfRecordSets    ResourceGroup      ZoneType
----------  -----------------------  --------------------------------------  --------------------  -----------------  ----------
global      10000                    glitch739.az.cubix-pe.hu                4                     course-baseline    Public
global      10000                    project-x.dev.glitch739.az.cubix-pe.hu  4                     project-x-dev-dns  Public
global      10000                    project-x.sbx.glitch739.az.cubix-pe.hu  4                     project-x-sbx-dns  Public

$ az network dns record-set list --resource-group project-x-dev-dns --zone-name project-x.dev.glitch739.az.cubix-pe.hu -o table
TTL     Fqdn                                              Name      ProvisioningState    ResourceGroup
------  ------------------------------------------------  --------  -------------------  -----------------
172800  project-x.dev.glitch739.az.cubix-pe.hu.           @         Succeeded            project-x-dev-dns
3600    project-x.dev.glitch739.az.cubix-pe.hu.           @         Succeeded            project-x-dev-dns
300     a-colors.project-x.dev.glitch739.az.cubix-pe.hu.  a-colors  Succeeded            project-x-dev-dns
300     colors.project-x.dev.glitch739.az.cubix-pe.hu.    colors    Succeeded            project-x-dev-dns

$ kubectl --context project-x-dev get -A pods,ingress,ClusterIssuer,secrets,namespace
NAMESPACE            NAME                                                      READY   STATUS    RESTARTS   AGE
cert-manager         pod/cert-manager-55bb6b47cf-x86r6                         1/1     Running   0          77s
cert-manager         pod/cert-manager-cainjector-7c84589448-j7fj9              1/1     Running   0          77s
cert-manager         pod/cert-manager-webhook-7949787cd9-bnkw9                 1/1     Running   0          77s
colors               pod/colors-colors-demo-app-5ffff85675-6hhh8               1/1     Running   0          43s
external-dns         pod/external-dns-6565cdf684-7k9hp                         1/1     Running   0          104s
ingress-controller   pod/traefik-5459f6f97f-4dpdb                              1/1     Running   0          2m1s
kube-system          pod/azure-cns-pjcgv                                       2/2     Running   0          8m8s
kube-system          pod/azure-ip-masq-agent-hk46r                             1/1     Running   0          8m8s
kube-system          pod/azure-wi-webhook-controller-manager-b4776f6f6-jvnbl   1/1     Running   0          8m31s
kube-system          pod/azure-wi-webhook-controller-manager-b4776f6f6-wzql5   1/1     Running   0          8m31s
kube-system          pod/cloud-node-manager-mmx7p                              1/1     Running   0          8m8s
kube-system          pod/coredns-5bf45f87d-g8xvw                               1/1     Running   0          7m19s
kube-system          pod/coredns-5bf45f87d-n29qx                               1/1     Running   0          8m31s
kube-system          pod/coredns-autoscaler-7467554f77-vgjc5                   1/1     Running   0          8m31s
kube-system          pod/csi-azuredisk-node-8x544                              3/3     Running   0          8m8s
kube-system          pod/csi-azurefile-node-7w7gs                              4/4     Running   0          8m8s
kube-system          pod/konnectivity-agent-549658645d-d8jb7                   1/1     Running   0          7m20s
kube-system          pod/konnectivity-agent-549658645d-xs8x2                   1/1     Running   0          8m28s
kube-system          pod/konnectivity-agent-autoscaler-55f64d9857-lpvfk        1/1     Running   0          8m28s
kube-system          pod/kube-proxy-f9wt6                                      1/1     Running   0          8m8s
kube-system          pod/metrics-server-665ddcfb9-2j2nc                        2/2     Running   0          7m15s
kube-system          pod/metrics-server-665ddcfb9-542hw                        2/2     Running   0          7m15s

NAMESPACE   NAME                                               CLASS     HOSTS                                           ADDRESS           PORTS     AGE
colors      ingress.networking.k8s.io/colors-colors-demo-app   traefik   colors.project-x.dev.glitch739.az.cubix-pe.hu   135.116.221.148   80, 443   44s

NAMESPACE   NAME                                        READY   AGE
            clusterissuer.cert-manager.io/letsencrypt   True    50s

NAMESPACE            NAME                                                            TYPE                            DATA   AGE
cert-manager         secret/cert-manager-webhook-ca                                  Opaque                          3      74s
cert-manager         secret/letsencrypt-account-key                                  Opaque                          1      51s
cert-manager         secret/sh.helm.release.v1.cert-manager.v1                       helm.sh/release.v1              1      83s
colors               secret/blue-tls                                                 kubernetes.io/tls               2      15s
colors               secret/sh.helm.release.v1.colors.v1                             helm.sh/release.v1              1      46s
external-dns         secret/external-dns-azure                                       Opaque                          1      111s
external-dns         secret/sh.helm.release.v1.external-dns.v1                       helm.sh/release.v1              1      108s
ingress-controller   secret/sh.helm.release.v1.traefik.v1                            helm.sh/release.v1              1      2m8s
kube-system          secret/azure-wi-webhook-server-cert                             Opaque                          3      8m56s
kube-system          secret/bootstrap-token-kdvacw                                   bootstrap.kubernetes.io/token   4      8m24s
kube-system          secret/konnectivity-certs                                       Opaque                          3      8m30s
kube-system          secret/sh.helm.release.v1.aks-managed-overlay-upgrade-data.v5   helm.sh/release.v1              1      3m32s
kube-system          secret/sh.helm.release.v1.aks-managed-overlay-upgrade-data.v6   helm.sh/release.v1              1      94s
kube-system          secret/sh.helm.release.v1.aks-managed-workload-identity.v4      helm.sh/release.v1              1      3m1s
kube-system          secret/sh.helm.release.v1.aks-managed-workload-identity.v5      helm.sh/release.v1              1      56s

NAMESPACE   NAME                           STATUS   AGE
            namespace/cert-manager         Active   84s
            namespace/colors               Active   46s
            namespace/default              Active   9m20s
            namespace/external-dns         Active   113s
            namespace/ingress-controller   Active   2m9s
            namespace/kube-node-lease      Active   9m20s
            namespace/kube-public          Active   9m20s
            namespace/kube-system          Active   9m20s

$ az identity list -o table
ClientId                              IsolationScope    Location       Name                       PrincipalId                           ResourceGroup            TenantId
------------------------------------  ----------------  -------------  -------------------------  ------------------------------------  -----------------------  ------------------------------------
cc8ff5e2-1969-41c9-a1ff-1efe7d693bef  None              swedencentral  project-x-sbx-externaldns  8702311c-cf60-4b34-b0a6-eff51af6136f  project-x-sbx-aks        94e960cc-b395-462d-9e12-92ba6eb921eb
39fd130d-487f-40c5-8885-97e2159d4446  None              swedencentral  project-x-sbx-agentpool    154e75f6-9919-419e-a005-e5474f66e79b  project-x-sbx-aks-nodes  94e960cc-b395-462d-9e12-92ba6eb921eb
7b6d3a83-a5a5-4337-ae4e-08e0985e0e49  None              swedencentral  project-x-dev-externaldns  ee172c80-6e72-40ee-95f7-beb223d00314  project-x-dev-aks        94e960cc-b395-462d-9e12-92ba6eb921eb
41395e01-99a2-4be3-8ee2-fd82348c5649  None              swedencentral  project-x-dev-agentpool    1f157e83-a8a4-4c5a-91f3-351013cc7845  project-x-dev-aks-nodes  94e960cc-b395-462d-9e12-92ba6eb921eb

$ az identity federated-credential list --resource-group project-x-dev-aks --identity-name project-x-dev-externaldns -o table
Issuer                                                                                                                   Name          ResourceGroup      Subject
-----------------------------------------------------------------------------------------------------------------------  ------------  -----------------  -----------------------------------------------
https://swedencentral.oic.prod-aks.azure.com/94e960cc-b395-462d-9e12-92ba6eb921eb/146237c4-84ef-423f-97bd-e31c43ef9e7f/  external-dns  project-x-dev-aks  system:serviceaccount:external-dns:external-dns

$ az ad group list -o table
CreatedDateTime       Description                                  DisplayName                    IsAssignableToRole    MailEnabled    MailNickname    RenewedDateTime       SecurityEnabled    SecurityIdentifier
--------------------  -------------------------------------------  -----------------------------  --------------------  -------------  --------------  --------------------  -----------------  ----------------------------------------------------
2026-12-13T19:15:39Z  project-x-sbx AKS klaszter platformadminjai  project-x-sbx-platform-admins  False                 False          ba4f4356-d      2026-12-13T19:15:39Z  True               S-1-12-1-1433960691-1171736113-687105463-4200703431
2026-12-13T19:30:36Z  project-x-dev AKS klaszter platformadminjai  project-x-dev-platform-admins  False                 False          2df8e09b-5      2026-12-13T19:30:36Z  True               S-1-12-1-3659649648-1155199841-1142940568-2106051243

$ az role assignment list --all -o table
Principal                                                               Role                                         Scope
----------------------------------------------------------------------  -------------------------------------------  ----------------------------------------------------------------------------------------------------------------------------------------------------------------
szilagyi.gabor739_gmail.com#EXT#@szilagyigabor739gmail.onmicrosoft.com  Owner                                        /subscriptions/a1e1352b-ea57-434e-8d3f-d8f9949664c5
szilagyi.gabor739_gmail.com#EXT#@szilagyigabor739gmail.onmicrosoft.com  Storage Blob Data Contributor                /subscriptions/a1e1352b-ea57-434e-8d3f-d8f9949664c5/resourceGroups/course-baseline/providers/Microsoft.Storage/storageAccounts/platencbglitch739
08dfff66-2f36-4cab-bf7e-e0a34af0473c                                    Contributor                                  /subscriptions/a1e1352b-ea57-434e-8d3f-d8f9949664c5/resourceGroups/project-x-sbx-aks-nodes
cc8ff5e2-1969-41c9-a1ff-1efe7d693bef                                    Reader                                       /subscriptions/a1e1352b-ea57-434e-8d3f-d8f9949664c5/resourceGroups/project-x-sbx-dns
cc8ff5e2-1969-41c9-a1ff-1efe7d693bef                                    DNS Zone Contributor                         /subscriptions/a1e1352b-ea57-434e-8d3f-d8f9949664c5/resourceGroups/project-x-sbx-dns/providers/Microsoft.Network/dnsZones/project-x.sbx.glitch739.az.cubix-pe.hu
project-x-sbx-platform-admins                                           Azure Kubernetes Service RBAC Cluster Admin  /subscriptions/a1e1352b-ea57-434e-8d3f-d8f9949664c5/resourceGroups/project-x-sbx-aks/providers/Microsoft.ContainerService/managedClusters/project-x-sbx
project-x-sbx-platform-admins                                           Azure Kubernetes Service Cluster User Role   /subscriptions/a1e1352b-ea57-434e-8d3f-d8f9949664c5/resourceGroups/project-x-sbx-aks/providers/Microsoft.ContainerService/managedClusters/project-x-sbx
192f3565-f2e0-4290-9f5d-ab58973e8f5e                                    Contributor                                  /subscriptions/a1e1352b-ea57-434e-8d3f-d8f9949664c5/resourceGroups/project-x-dev-aks-nodes
7b6d3a83-a5a5-4337-ae4e-08e0985e0e49                                    Reader                                       /subscriptions/a1e1352b-ea57-434e-8d3f-d8f9949664c5/resourceGroups/project-x-dev-dns
7b6d3a83-a5a5-4337-ae4e-08e0985e0e49                                    DNS Zone Contributor                         /subscriptions/a1e1352b-ea57-434e-8d3f-d8f9949664c5/resourceGroups/project-x-dev-dns/providers/Microsoft.Network/dnsZones/project-x.dev.glitch739.az.cubix-pe.hu
project-x-dev-platform-admins                                           Azure Kubernetes Service RBAC Cluster Admin  /subscriptions/a1e1352b-ea57-434e-8d3f-d8f9949664c5/resourceGroups/project-x-dev-aks/providers/Microsoft.ContainerService/managedClusters/project-x-dev
project-x-dev-platform-admins                                           Azure Kubernetes Service Cluster User Role   /subscriptions/a1e1352b-ea57-434e-8d3f-d8f9949664c5/resourceGroups/project-x-dev-aks/providers/Microsoft.ContainerService/managedClusters/project-x-dev

$ terraform -chdir=/Users/geladmin/projects/cubix-platform-engineering/terraform state list
data.azurerm_client_config.current
data.azurerm_dns_zone.parent
azuread_group.platform_admins
azuread_group_member.platform_admins["851a3167-429a-4b72-8cb4-a4118ce1f37f"]
azurerm_dns_ns_record.delegation
azurerm_dns_zone.env
azurerm_federated_identity_credential.external_dns
azurerm_kubernetes_cluster.aks
azurerm_resource_group.aks
azurerm_resource_group.dns
azurerm_role_assignment.external_dns_rg_reader
azurerm_role_assignment.external_dns_zone_contributor
azurerm_role_assignment.kube_admin
azurerm_role_assignment.kube_user
azurerm_user_assigned_identity.external_dns
local_file.external_dns_azure_json
local_file.external_dns_values

$ curl -sSI https://colors.project-x.dev.glitch739.az.cubix-pe.hu
HTTP/2 200 
accept-ranges: bytes
content-type: text/html; charset=utf-8
date: Sun, 13 Dec 2026 19:42:05 GMT
last-modified: Sat, 11 Dec 2021 00:39:55 GMT
content-length: 1395
```
