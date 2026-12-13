# Argo CD: telepítés, Entra ID belépés és a két projekt.
#
# A Terraform innentől csak az Argo CD-t telepíti közvetlenül Helmmel. A
# Traefik, az ExternalDNS, a cert-manager, a ClusterIssuer és a demo app Argo CD
# Application lett (modules/argocd-app), ezeket az Argo CD tartja folyamatosan
# a kívánt állapotban.

locals {
  argocd_namespace = "argocd"
  argocd_hostname  = "argocd.${azurerm_dns_zone.env.name}"

  argocd_project_platform = "platform"
  argocd_project_product  = "product"

  # A platform komponensei ide települnek. A product projekt ezekbe nem nyúlhat.
  platform_namespaces = ["ingress-controller", "external-dns", "cert-manager"]
}

# --- Entra ID belépés ---------------------------------------------------------
# Az admin jelszót nem használom: a belépés Entra ID-vel megy, a jogot a
# platform-admins csoport adja. Client secret sincs, az argocd-server workload
# identityvel igazolja magát az Entra ID felé, ugyanúgy, mint az ExternalDNS.

resource "azuread_application" "argocd" {
  display_name     = "${local.resource_basename}-argocd"
  sign_in_audience = "AzureADMyOrg"

  # A pipeline identitása Application Developer szereppel csak a saját
  # alkalmazásait kezelheti, ezért tulajdonosnak kell lennie. A platformadminok
  # is tulajdonosok, hogy a portálon is hozzáférjenek.
  owners = local.platform_admins

  # A tokenbe bekerülnek a felhasználó biztonsági csoportjai, az Argo CD RBAC
  # ezek alapján osztja a jogot.
  group_membership_claims = ["SecurityGroup"]

  web {
    redirect_uris = ["https://${local.argocd_hostname}/auth/callback"]
  }

  required_resource_access {
    resource_app_id = "00000003-0000-0000-c000-000000000000" # Microsoft Graph
    resource_access {
      id   = "e1fe6dd8-ba31-4d61-89e7-88639da4683d" # User.Read
      type = "Scope"
    }
  }
}

# A service principalt (Enterprise application) szándékosan nem a Terraform
# hozza létre: az első belépéskor, a hozzájárulásnál az Entra ID magától
# létrehozza, és az alkalmazással együtt törli. Application Developer szereppel
# a pipeline nem tudná rendesen kezelni.

resource "azuread_application_federated_identity_credential" "argocd" {
  application_id = azuread_application.argocd.id
  display_name   = "argocd-server"
  description    = "Az argocd-server ServiceAccount (${local.resource_basename})"
  audiences      = ["api://AzureADTokenExchange"]
  issuer         = azurerm_kubernetes_cluster.aks.oidc_issuer_url
  subject        = "system:serviceaccount:${local.argocd_namespace}:argocd-server"
}

# --- Argo CD ------------------------------------------------------------------

resource "helm_release" "argocd" {
  name             = "argocd"
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = "10.20.9"
  namespace        = local.argocd_namespace
  create_namespace = true

  values = [yamlencode({
    global = { domain = local.argocd_hostname }

    # Dex nem kell, az Argo CD közvetlenül az Entra ID-hez fordul.
    dex = { enabled = false }

    configs = {
      # A TLS-t a Traefik zárja le, mögötte az argocd-server HTTP-n fut.
      params = { "server.insecure" = true }

      cm = {
        "admin.enabled" = false
        "oidc.config" = yamlencode({
          name                   = "Entra ID"
          issuer                 = "https://login.microsoftonline.com/${data.azurerm_client_config.current.tenant_id}/v2.0"
          clientID               = azuread_application.argocd.client_id
          azure                  = { useWorkloadIdentity = true }
          requestedIDTokenClaims = { groups = { essential = true } }
          requestedScopes        = ["openid", "profile", "email"]
        })
      }

      # Aki nem tagja a platform-admins csoportnak, be tud lépni, de nem lát
      # semmit (policy.default üres).
      rbac = {
        "policy.default" = ""
        "scopes"         = "[groups]"
        "policy.csv"     = "g, ${azuread_group.platform_admins.object_id}, role:admin\n"
      }
    }

    server = {
      podLabels = { "azure.workload.identity/use" = "true" }
      serviceAccount = {
        annotations = { "azure.workload.identity/client-id" = azuread_application.argocd.client_id }
      }

      # Az ingress a Traefik, az ExternalDNS és a cert-manager után kezd el
      # működni. Ezeket már az Argo CD telepíti, a tanúsítvány pár perc múlva
      # magától elkészül (argocd-server-tls).
      ingress = {
        enabled          = true
        ingressClassName = "traefik"
        annotations      = { "cert-manager.io/cluster-issuer" = "letsencrypt" }
        tls              = true
      }
    }
  })]

  depends_on = [
    time_sleep.rbac_propagation,
    azuread_application_federated_identity_credential.argocd,
  ]
}

# --- Projektek ----------------------------------------------------------------
# platform: a közös infrastruktúra, klaszterszintű erőforrásokkal (CRD,
#           ClusterRole, webhook, IngressClass, ClusterIssuer)
# product:  a fejlesztők alkalmazásai; a platform namespace-eibe nem telepíthet,
#           klaszterszintű erőforrásból csak namespace-t hozhat létre

resource "helm_release" "argocd_projects" {
  name       = "argocd-projects"
  repository = "https://bedag.github.io/helm-charts"
  chart      = "raw"
  version    = "2.0.2"
  namespace  = local.argocd_namespace

  values = [yamlencode({
    resources = [
      {
        apiVersion = "argoproj.io/v1alpha1"
        kind       = "AppProject"
        metadata   = { name = local.argocd_project_platform, namespace = local.argocd_namespace }
        spec = {
          description = "Platform komponensek: ingress, DNS, tanúsítványok"
          sourceRepos = [
            "https://traefik.github.io/charts",
            "https://kubernetes-sigs.github.io/external-dns/",
            "https://charts.jetstack.io",
            "https://bedag.github.io/helm-charts",
          ]
          destinations = [
            for ns in local.platform_namespaces : { server = "https://kubernetes.default.svc", namespace = ns }
          ]
          clusterResourceWhitelist = [{ group = "*", kind = "*" }]
        }
      },
      {
        apiVersion = "argoproj.io/v1alpha1"
        kind       = "AppProject"
        metadata   = { name = local.argocd_project_product, namespace = local.argocd_namespace }
        spec = {
          description = "A fejlesztők alkalmazásai"
          sourceRepos = ["oci://docker.io/ecklm/*"]
          destinations = concat(
            [
              for ns in concat(local.platform_namespaces, [local.argocd_namespace, "kube-system"]) :
              { server = "https://kubernetes.default.svc", namespace = "!${ns}" }
            ],
            [{ server = "https://kubernetes.default.svc", namespace = "*" }],
          )
          clusterResourceWhitelist = [{ group = "", kind = "Namespace" }]
        }
      },
    ]
  })]

  depends_on = [helm_release.argocd]
}
