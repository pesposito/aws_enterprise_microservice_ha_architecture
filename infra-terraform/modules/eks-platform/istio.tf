# Istio ambient mode: base + istiod + ztunnel + CNI
resource "helm_release" "istio_base" {
  name             = "istio-base"
  namespace        = "istio-system"
  create_namespace = true
  repository       = "https://istio-release.storage.googleapis.com/charts"
  chart            = "base"
  version          = "1.24.1"

  set {
    name  = "defaultRevision"
    value = "default"
  }
}

resource "helm_release" "istio_cni" {
  name       = "istio-cni"
  namespace  = "istio-system"
  repository = "https://istio-release.storage.googleapis.com/charts"
  chart      = "cni"
  version    = "1.24.1"

  set {
    name  = "profile"
    value = "ambient"
  }
  depends_on = [helm_release.istio_base]
}

resource "helm_release" "istiod" {
  name       = "istiod"
  namespace  = "istio-system"
  repository = "https://istio-release.storage.googleapis.com/charts"
  chart      = "istiod"
  version    = "1.24.1"

  set {
    name  = "profile"
    value = "ambient"
  }
  set {
    name  = "pilot.replicaCount"
    value = "2"
  }
  set {
    name  = "meshConfig.accessLogFile"
    value = "/dev/stdout"
  }
  depends_on = [helm_release.istio_cni]
}

resource "helm_release" "ztunnel" {
  name       = "ztunnel"
  namespace  = "istio-system"
  repository = "https://istio-release.storage.googleapis.com/charts"
  chart      = "ztunnel"
  version    = "1.24.1"

  depends_on = [helm_release.istiod]
}
