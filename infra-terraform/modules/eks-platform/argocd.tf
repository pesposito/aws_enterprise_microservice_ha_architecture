resource "helm_release" "argocd" {
  name             = "argocd"
  namespace        = "argocd"
  create_namespace = true
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = "7.7.5"

  values = [yamlencode({
    global = {
      domain = var.argocd_host
    }
    configs = {
      params = {
        "server.insecure" = true # TLS terminated at ALB
      }
      secret = var.argocd_admin_password_bcrypt != "" ? {
        argocdServerAdminPassword = var.argocd_admin_password_bcrypt
      } : {}
    }
    controller = {
      replicas = 2
      metrics  = { enabled = true, serviceMonitor = { enabled = true } }
    }
    repoServer = {
      replicas = 2
      metrics  = { enabled = true }
    }
    server = {
      replicas = 2
      metrics  = { enabled = true }
      ingress = {
        enabled          = true
        controller       = "aws"
        ingressClassName = "alb"
        hostname         = var.argocd_host
        annotations = {
          "alb.ingress.kubernetes.io/scheme"           = "internet-facing"
          "alb.ingress.kubernetes.io/target-type"      = "ip"
          "alb.ingress.kubernetes.io/listen-ports"     = "[{\"HTTPS\":443}]"
          "alb.ingress.kubernetes.io/ssl-redirect"     = "443"
          "alb.ingress.kubernetes.io/healthcheck-path" = "/healthz"
        }
      }
    }
    applicationSet = {
      replicas = 2
    }
    redis-ha = {
      enabled = true
    }
  })]

  depends_on = [helm_release.aws_lb_controller]
}

# Argo Rollouts for canary deployments
resource "helm_release" "argo_rollouts" {
  name             = "argo-rollouts"
  namespace        = "argo-rollouts"
  create_namespace = true
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-rollouts"
  version          = "2.37.7"

  set {
    name  = "controller.replicas"
    value = "2"
  }
  set {
    name  = "dashboard.enabled"
    value = "true"
  }
}
