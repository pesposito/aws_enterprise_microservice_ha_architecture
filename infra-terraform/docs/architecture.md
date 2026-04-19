# Architecture — Diagrammes

Chaque diagramme est focalisé sur une couche, pour limiter la densité visuelle et rester lisible. Rendu natif dans GitHub / VSCode / mermaid.live.

## Index

| # | Vue | Fichier |
|---|---|---|
| 1 | **Overview** — Edge → ALB → EKS → Data (haut niveau) | ci-dessous |
| 2 | **Networking** — VPC, subnets 3 AZ, NAT, IGW, VPC Endpoints | [architecture-networking.md](architecture-networking.md) |
| 3 | **Data layer** — Aurora, Redis, MSK, S3, DynamoDB | [architecture-data.md](architecture-data.md) |
| 4 | **CI/CD** — GitHub Actions → ECR → ArgoCD → Argo Rollouts | [architecture-cicd.md](architecture-cicd.md) |
| 5 | **Observability** — logs / metrics / traces / alerting | [architecture-observability.md](architecture-observability.md) |
| 6 | **Security** *(bonus)* — KMS, IAM, GuardDuty, WAF, Secrets | [architecture-security.md](architecture-security.md) |
| 7 | **DR / Multi-region** *(bonus)* — failover eu-central-1 | [architecture-dr.md](architecture-dr.md) |

---

## 1️⃣ Overview — vue haut niveau

Flux principal client → services → données. Volontairement épuré : pas de détails subnets/AZ/sécurité (voir les vues dédiées).

```mermaid
flowchart LR
  classDef edge    fill:#ffe8cc,stroke:#d97706,color:#000
  classDef compute fill:#ddd6fe,stroke:#6d28d9,color:#000
  classDef data    fill:#fce7f3,stroke:#be185d,color:#000
  classDef ext     fill:#e5e7eb,stroke:#374151,color:#000

  User([End Users / Partners]):::ext

  subgraph EDGE["① Edge"]
    R53[Route 53]:::edge
    CF[CloudFront<br/>+ WAF + Shield]:::edge
  end

  subgraph LB["② Load Balancer"]
    ALB[Public ALB]:::edge
  end

  subgraph COMPUTE["③ EKS Cluster — eu-west-3 — 3 AZ"]
    ISTIO[Istio Ingress]:::compute
    PODS[Microservices Pods<br/>mTLS • Karpenter<br/>ArgoCD • Argo Rollouts]:::compute
  end

  subgraph DATA["④ Data layer"]
    AURORA[(Aurora PG 16)]:::data
    REDIS[(Redis cluster)]:::data
    MSK[(MSK Kafka)]:::data
    S3[(S3)]:::data
    DDB[(DynamoDB)]:::data
  end

  User --> R53 --> CF --> ALB --> ISTIO --> PODS
  PODS --> AURORA
  PODS --> REDIS
  PODS --> MSK
  PODS --> S3
  PODS --> DDB
```

### Légende des flux

| # | Segment | Rôle |
|---|---|---|
| ① | Edge | DNS + CDN + protection L7 (WAF, DDoS) |
| ② | Load Balancer | Point d'entrée régional HTTPS, TLS termination |
| ③ | EKS Cluster | Compute unique multi-AZ, service mesh, platform add-ons |
| ④ | Data layer | Persistance : relationnel, cache, streaming, objet, key-value |
