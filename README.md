<table border="0"><tr>
<td valign="bottom" width="140">
  <a href="https://inforconsult.fr"><img src="docs/logo.png" alt="Inforconsult" height="120"/></a>
</td>
<td valign="bottom">
  <h1>AWS Microservices HA — Enterprise Architecture</h1>
</td>
</tr></table>

> **Design & Infrastructure-as-Code** pour une plateforme microservices haute disponibilité sur AWS, déployable sur EKS avec Terraform.
> Projet de démonstration illustrant les patterns d'architecture cloud attendus en environnement entreprise (grands comptes / production critique).

[![Terraform](https://img.shields.io/badge/Terraform-%3E%3D1.9-7B42BC?logo=terraform&logoColor=white)](https://www.terraform.io/)
[![AWS](https://img.shields.io/badge/AWS-eu--west--3-FF9900?logo=amazonaws&logoColor=white)](https://aws.amazon.com/)
[![Kubernetes](https://img.shields.io/badge/Kubernetes-1.31-326CE5?logo=kubernetes&logoColor=white)](https://kubernetes.io/)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

---

## 🎯 Objectif

Concevoir une architecture AWS **complète, réaliste et crédible** pour une plateforme microservices :
- **Haute disponibilité** multi-AZ obligatoire
- **Scalabilité horizontale** (Karpenter, HPA, Cluster Autoscaler)
- **Sécurité by design** (Zero Trust, least privilege, defense in depth)
- **Observabilité** complète (logs / metrics / traces / alerting)
- **Résilience** applicative + infra (failover auto, canary, DR multi-region)
- **Opérabilité** via GitOps (ArgoCD + Argo Rollouts)

## 🏗️ Architecture (vue haut niveau)

```mermaid
flowchart LR
  classDef edge    fill:#ffe8cc,stroke:#d97706,color:#000
  classDef compute fill:#ddd6fe,stroke:#6d28d9,color:#000
  classDef data    fill:#fce7f3,stroke:#be185d,color:#000
  classDef ext     fill:#e5e7eb,stroke:#374151,color:#000

  User([Users / Partners]):::ext
  R53[Route 53]:::edge
  CF[CloudFront<br/>+ WAF + Shield]:::edge
  ALB[Public ALB]:::edge
  ISTIO[Istio Ingress]:::compute
  PODS[Microservices Pods<br/>Karpenter • ArgoCD<br/>Argo Rollouts]:::compute
  AURORA[(Aurora PG 16)]:::data
  REDIS[(Redis cluster)]:::data
  MSK[(MSK Kafka)]:::data
  S3[(S3)]:::data
  DDB[(DynamoDB)]:::data

  User --> R53 --> CF --> ALB --> ISTIO --> PODS
  PODS --> AURORA
  PODS --> REDIS
  PODS --> MSK
  PODS --> S3
  PODS --> DDB
```

Diagrammes détaillés par couche disponibles dans [`infra-terraform/docs/`](infra-terraform/docs/) :

| # | Couche | Doc |
|---|---|---|
| 1 | Overview haut niveau | [architecture.md](infra-terraform/docs/architecture.md) |
| 2 | Networking — VPC, subnets 3 AZ, NAT, Endpoints | [architecture-networking.md](infra-terraform/docs/architecture-networking.md) |
| 3 | Data layer — Aurora, Redis, MSK, S3, DynamoDB | [architecture-data.md](infra-terraform/docs/architecture-data.md) |
| 4 | CI/CD — GitOps avec ArgoCD + Argo Rollouts | [architecture-cicd.md](infra-terraform/docs/architecture-cicd.md) |
| 5 | Observability — logs / metrics / traces / alerting | [architecture-observability.md](infra-terraform/docs/architecture-observability.md) |
| 6 | Security — KMS, IAM, GuardDuty, WAF, Secrets | [architecture-security.md](infra-terraform/docs/architecture-security.md) |
| 7 | Disaster Recovery — multi-region pilot light | [architecture-dr.md](infra-terraform/docs/architecture-dr.md) |

Brief initial ayant servi de cahier des charges : [docs/brief.md](docs/brief.md).

## 📐 Architecture détaillée

Les sections suivantes déroulent chaque couche avec les schémas correspondants. Tous les diagrammes ont été produits en Mermaid puis exportés en SVG (vectoriel, zoom sans perte).

### Vue d'ensemble

![Vue d'ensemble de l'architecture](infra-terraform/docs/architecture-1.svg)

Le trafic client entre par **Route 53** (DNS + health checks multi-region), traverse **CloudFront** pour la terminaison TLS en edge et la protection L7 (WAFv2 + Shield Advanced), puis atterrit sur un **ALB public** régional. Celui-ci cible directement les pods via l'**Istio IngressGateway** déployé sur un **cluster EKS unique multi-AZ**. Les microservices communiquent entre eux en **mTLS** automatique grâce à Istio ambient, et accèdent aux stores persistants via des security groups dédiés : **Aurora** (relationnel), **Redis** (cache), **MSK** (streaming), **S3** (objet), **DynamoDB** (key-value). La totalité du trafic AWS API sort par **VPC Endpoints** (pas de NAT), et **Karpenter** provisionne dynamiquement les nodes selon la charge.

### Networking — VPC, subnets, NAT, VPC Endpoints

![Topologie VPC par AZ](infra-terraform/docs/architecture-networking-1.svg)

Le **VPC production** (`10.0.0.0/16`) est réparti symétriquement sur les **3 AZ d'eu-west-3**. Chaque AZ contient trois tiers : **Public** (ALB ENI + NAT Gateway local), **Private-App** (nodes EKS et Istio ztunnel) et **Private-Data** (Aurora, Redis, MSK — isolée d'Internet, accès uniquement via VPC Endpoints). Un **NAT Gateway par AZ** évite tout SPOF et supprime les frais cross-AZ. Les subnets data n'ont **aucune route par défaut** — c'est un isolement réseau strict.

![VPC Endpoints](infra-terraform/docs/architecture-networking-2.svg)

Pour éviter que le trafic vers les services AWS managés ne sorte sur Internet via NAT, on provisionne des **VPC Endpoints Gateway** (gratuits : S3, DynamoDB) et **Interface** (payants mais scoped : ECR, STS, Secrets Manager, KMS, CloudWatch Logs, SSM, SQS, SNS, ELB, EKS API). Gain : **coût NAT réduit**, **latence inférieure**, **aucune donnée sensible ne traverse Internet public**.

### Data layer — Aurora, Redis, MSK, S3, DynamoDB

![Vue d'ensemble data layer](infra-terraform/docs/architecture-data-1.svg)

Cinq stores complémentaires selon le profil d'accès : **Aurora PostgreSQL** pour les transactions ACID, **ElastiCache Redis** pour les lectures à faible latence et les sessions, **MSK** pour le streaming d'événements (CDC, pub/sub, async), **S3** pour l'objet et les backups, **DynamoDB** pour les clés-valeurs à haute écriture (idempotency, feature flags). Tous chiffrés KMS, tous multi-AZ, tous avec stratégie de backup distincte.

![Aurora PostgreSQL detail](infra-terraform/docs/architecture-data-2.svg)

**Aurora PostgreSQL 16** en cluster HA : un writer + deux readers sur des AZ distinctes, storage distribué Aurora (6 copies répliquées automatiquement sur 3 AZ, self-healing). Les pods passent systématiquement par **RDS Proxy** pour le connection pooling (évite la saturation de `max_connections` lors du scaling K8s) et récupèrent leurs credentials via **Secrets Manager** avec rotation 90j. `rds.force_ssl=1`, `pgaudit` activé, IAM DB auth possible pour éliminer les passwords applicatifs.

![ElastiCache Redis cluster mode](infra-terraform/docs/architecture-data-3.svg)

**ElastiCache Redis 7** en **cluster mode enabled** : 3 shards (sharding automatique par slot hash), chacun avec 2 replicas cross-AZ. Failover automatique en < 30s en cas de perte d'un primary. TLS in-transit + at-rest (KMS), AUTH token stocké dans Secrets Manager. Usage typique : session store, rate limiting distribué, cache lecture (pattern cache-aside).

![Amazon MSK (Kafka)](infra-terraform/docs/architecture-data-4.svg)

**Amazon MSK** (Kafka 3.7 managé) : 3 brokers répartis sur 3 AZ avec **replication factor 3** et `min.insync.replicas=2` — on tolère la perte d'un broker sans perte de message. **Tiered Storage** activé pour une rétention longue durée sur S3 sans coût broker. Glue Schema Registry pour la gouvernance Avro (compatibilité forward/backward), mTLS + IAM ACLs pour l'authentification producers/consumers.

![S3 & DynamoDB](infra-terraform/docs/architecture-data-5.svg)

**S3** organisé par domaine (user-uploads, exports, artifacts, backups, logs) avec lifecycle automatique (Standard → IA → Glacier IR → Glacier Deep) et **Object Lock Compliance** pour les backups critiques. **Cross-Region Replication (CRR)** vers eu-central-1 pour la DR. **DynamoDB** pour les tables à forte écriture (sessions, idempotency) avec **Global Tables** (réplication active-active multi-region) et **PITR 35j**. DynamoDB Streams capture les changements pour alimenter des Lambda réactives.

### CI/CD — Build, Scan, Deploy (GitOps)

![Pipeline CI/CD GitOps](infra-terraform/docs/architecture-cicd-1.svg)

Pipeline 4 étages : **(1) Source** (GitHub app repo + GitOps repo séparé), **(2) CI** sur GitHub Actions avec runners self-hosted (ARC sur EKS, auto-scalés par Karpenter) qui enchaîne lint → tests → SAST Semgrep → SCA Trivy → build → SBOM Syft → sign Cosign keyless → push ECR → bump image tag dans GitOps via PR auto, **(3) Registry** ECR avec Inspector scan et signatures Cosign, **(4) CD** sur EKS où ArgoCD détecte le PR mergé, Kyverno vérifie la signature via `verifyImages`, et Argo Rollouts pilote un canary progressif (5% → 25% → 50% → 100%) avec analyse Prometheus en temps réel — rollback automatique si l'error rate ou la latence p95 dépassent le seuil.

![Promotion entre environnements](infra-terraform/docs/architecture-cicd-2.svg)

Progression contrôlée : **dev** (auto-deploy sur merge main), **staging** (auto-deploy + tests E2E Playwright), **prod** (déploiement uniquement sur tag `vX.Y.Z` avec approbation manuelle via GitHub Environments). Pas de "magic deploy direct vers prod" — chaque release traverse le même pipeline avec ses gates de validation.

### Observability — Logs, Metrics, Traces, Alerting

![Vue d'ensemble des 3 piliers](infra-terraform/docs/architecture-observability-1.svg)

Trois piliers classiques (logs / metrics / traces) + une voie d'alerting unifiée. Les pods émettent des logs JSON structurés, exposent un endpoint `/metrics` Prometheus, et sont auto-instrumentés OpenTelemetry. Trois agents K8s collectent et forwardent : **Fluent Bit** (DaemonSet) pour les logs, **OTel Collector** pour les traces, **Prometheus agent** pour les métriques. Tout converge vers **Amazon Managed Grafana** comme pane of glass unique (datasources AMP + CloudWatch + X-Ray + Loki).

![Pilier Logs](infra-terraform/docs/architecture-observability-2.svg)

Logs tiérés en 3 niveaux : **hot** sur CloudWatch Logs (30j, requêtage Logs Insights), **warm** sur Loki self-hosted avec backend S3 (90j, requêtage LogQL low-cost), **cold** sur S3 Glacier Deep avec Object Lock (7 ans pour conformité). Tous les logs sont enrichis avec `trace_id` et `correlation_id` pour la corrélation bout-en-bout.

![Pilier Métriques + SLO](infra-terraform/docs/architecture-observability-3.svg)

Métriques agrégées dans **Amazon Managed Prometheus** (AMP) avec rétention 150j native. Sources multiples : `/metrics` applicatifs (RED — Rate/Errors/Duration), Node Exporter (USE — Utilization/Saturation/Errors), kube-state-metrics, Istio telemetry, cAdvisor. Au-dessus, des **recording rules SLO** à la Google SRE (burn rate multi-window 1h/6h/24h) exposent la consommation de l'error budget en temps réel plutôt que des alertes sur seuils bruts.

![Pilier Traces](infra-terraform/docs/architecture-observability-4.svg)

Instrumentation automatique (Java agent, Node SDK, Go OTel) avec propagation **W3C Trace Context** assurée par Istio via headers HTTP. Sampling hybride : **head-based 10%** en régime nominal + **tail-based 100%** pour les requêtes en erreur ou à latence > p99. Traces exportées vers AWS X-Ray (service map automatique) et optionnellement Grafana Tempo pour full-fidelity.

![Routing d'alerting](infra-terraform/docs/architecture-observability-5.svg)

Alertmanager d'AMP route les alertes par sévérité vers SNS, qui dispatch vers PagerDuty (P1/P2 — réveil on-call), Slack (P3/P4 — visibilité équipe), ou email (digest P5 — ops quotidienne). Chaque alerte porte une annotation `runbook_url` vers le runbook de résolution. **Alertes SLO-based** (burn rate) plutôt que seuils naïfs = moins de faux positifs, meilleure priorisation.

### Security — KMS, IAM, GuardDuty, WAF, Secrets

![Vue d'ensemble par pilier](infra-terraform/docs/architecture-security-1.svg)

Six piliers de sécurité structurants : **(1) Perimeter** (WAF + Shield + CloudFront TLS 1.2+), **(2) Identity & Access** (IAM Identity Center SSO + IRSA per-workload + Permissions Boundaries + SCPs org-level), **(3) Network security** (Security Groups SG-to-SG, NetworkPolicies Cilium, Istio AuthorizationPolicy L7), **(4) Cryptography** (KMS per-domain + Secrets Manager + ACM + mTLS partout), **(5) Detection** (GuardDuty + Security Hub + Config + CloudTrail + Inspector + Macie + Falco), **(6) Supply chain** (Cosign + Kyverno + SBOM + ECR scan).

![Organisation multi-comptes AWS](infra-terraform/docs/architecture-security-2.svg)

Organisation AWS multi-comptes via **Control Tower** : séparation stricte entre management, sécurité (GuardDuty master, Security Hub master), log-archive (CloudTrail org-wide en S3 Object Lock), workloads (prod / staging / dev), shared-services (ArgoCD, runners, ECR) et sandbox. Des **SCPs** au niveau OU empêchent les actions dangereuses (désactivation CloudTrail, régions hors EU, usage root). Chaque compte a un blast radius limité.

![Chiffrement — CMK par domaine](infra-terraform/docs/architecture-security-3.svg)

**KMS CMK séparées par domaine** (eks / rds / s3 / secrets / logs / ebs) avec rotation annuelle automatique. Les clés `secrets` et `rds` sont en **Multi-Region Keys (MRK)** pour permettre le déchiffrement direct en DR sans re-wrapping. Chaque service consommateur n'a accès qu'à la clé de son domaine via grants KMS — blast radius minimal si une clé est compromise.

![Accès humain sans bastion](infra-terraform/docs/architecture-security-4.svg)

**Aucun bastion EC2**. Les ingénieurs s'authentifient via Okta IdP → IAM Identity Center avec MFA obligatoire, puis accèdent aux ressources via : **SSM Session Manager** (EC2/EKS nodes — aucun port SSH ouvert, logs S3 complets), **EKS API** (access entries + SG restreint au CIDR corp), **RDS** via SSM port-forwarding + IAM DB auth, **Console AWS** via role assume. Un rôle break-glass `EmergencyAdmin` existe avec alerte SNS automatique à chaque usage.

### Disaster Recovery — Pilot Light multi-region

**Stratégie Pilot Light** en eu-central-1 : infrastructure Terraform appliquée mais en capacité minimale (control plane EKS + 1 node system), avec réplication continue des données (**Aurora Global Database** RPO < 1s, **DynamoDB Global Tables** active-active, **S3 CRR**, **Secrets Manager replicas**, **ECR cross-region replication**). En cas de perte région primaire, le runbook automatise : promotion Aurora Global → scale-up Karpenter en DR → failover Route 53 via health checks → vérification des secrets (MRK decrypt). **RTO cible ~30 minutes**, **RPO < 1 minute**. Détail complet dans [architecture-dr.md](infra-terraform/docs/architecture-dr.md).

## 🧰 Stack technique

**Compute / orchestration**
- Amazon EKS 1.31 (managed control plane multi-AZ)
- Karpenter 1.0 (node autoscaling, Spot + On-Demand mix)
- Istio 1.24 ambient mode (service mesh mTLS)
- ArgoCD 7.x + Argo Rollouts (GitOps + canary progressif)
- External Secrets Operator, ExternalDNS, AWS Load Balancer Controller

**Data**
- Aurora PostgreSQL 16 (1 writer + 2 readers + RDS Proxy + Global Database)
- ElastiCache Redis 7 (cluster mode, 3 shards × 2 replicas)
- Amazon MSK (Kafka 3.7, RF=3 avec Tiered Storage)
- S3 (KMS + lifecycle + Object Lock + CRR)
- DynamoDB (Global Tables, PITR)

**Edge / Security**
- CloudFront + WAFv2 (Core, KnownBadInputs, SQLi, Rate-based) + Shield Advanced
- Route 53 (health checks + failover records)
- KMS CMK par domaine (rotation annuelle + Multi-Region Keys)
- IAM Identity Center (SSO fédéré), IRSA (pas de credentials statiques)
- GuardDuty (EKS runtime + S3 + malware), Security Hub (AFSBP + CIS), Inspector v2

**Observability**
- Amazon Managed Prometheus (AMP) + Amazon Managed Grafana (AMG)
- AWS X-Ray + OpenTelemetry Collector
- Fluent Bit → CloudWatch Logs + Grafana Loki
- Alertmanager SLO burn-rate → SNS → PagerDuty + Slack

**CI/CD**
- GitHub Actions (OIDC federation, self-hosted ARC runners sur EKS)
- ECR (Inspector scan + Cosign signatures keyless)
- Kyverno (verifyImages admission)

## 📂 Structure du repo

```
.
├── README.md                         # (ce fichier)
├── LICENSE
├── .gitlab-ci.yml                    # pipeline validation Terraform
├── .pre-commit-config.yaml           # hooks locaux (fmt, tflint, tfsec)
├── docs/
│   └── brief.md                      # cahier des charges initial
└── infra-terraform/
    ├── README.md                     # détail Terraform
    ├── global/bootstrap/             # S3 state + DynamoDB lock (apply 1×)
    ├── modules/                      # modules réutilisables
    │   ├── network/                  # VPC, subnets, NAT, VPC Endpoints
    │   ├── security/                 # KMS CMK, GuardDuty, Security Hub
    │   ├── eks/                      # cluster EKS + OIDC/IRSA + addons
    │   ├── eks-platform/             # Karpenter, ArgoCD, Istio, ESO
    │   ├── data-aurora/              # Aurora PG + RDS Proxy
    │   ├── data-redis/               # Redis cluster mode
    │   ├── edge/                     # Route53 + CloudFront + WAF + ACM
    │   └── observability/            # AMP + AMG + log groups
    ├── envs/
    │   ├── prod/eu-west-3/           # composition production
    │   └── staging/eu-west-3/        # composition staging
    └── docs/                         # diagrammes Mermaid par couche
```

## 🚀 Quickstart (pour reproduire)

**Prérequis** : compte AWS (idéalement via AWS Organizations + Control Tower), AWS CLI configuré en SSO, `terraform >= 1.9`, `kubectl`, `helm`.

```bash
# 1. Bootstrap du remote state (une seule fois par compte + région)
cd infra-terraform/global/bootstrap
terraform init
terraform apply

# 2. Mettre l'AWS account ID dans backend.tf des envs
# 3. Déployer staging puis prod
cd ../../envs/prod/eu-west-3
cp example.tfvars terraform.tfvars   # et éditer les valeurs
terraform init
terraform plan -out plan.out
terraform apply plan.out
```

Détails complets et conventions : [infra-terraform/README.md](infra-terraform/README.md).

## 🧭 Décisions d'architecture majeures

| Choix | Alternative écartée | Raison |
|---|---|---|
| EKS managé | ECS Fargate | Écosystème K8s, portabilité, service mesh, talent market |
| Karpenter | Cluster Autoscaler | Provisioning < 60s vs 3-5min, bin-packing supérieur, consolidation native |
| Aurora + Global DB | RDS PostgreSQL multi-AZ | Storage distribué 6× répliqué, RPO < 1s cross-region |
| MSK (Kafka) | Kinesis | Écosystème Kafka (Connect, CDC Debezium), ordering strict par partition |
| Istio ambient | Linkerd | AuthZ L7, multi-cluster, traffic management granulaire |
| ArgoCD + GitOps | Helm push direct depuis CI | Déclaratif, drift detection, rollback trivial |
| Transit Gateway | VPC Peering | Scalable N VPC + on-prem, routing centralisé |
| SSM Session Manager | Bastion EC2 | Pas d'instance à patcher, audit natif IAM, logs S3 |

## 📏 Objectifs de service

| Scénario | RPO | RTO |
|---|---|---|
| Perte pod | 0 | < 30s |
| Perte d'une AZ | 0 | < 2 min |
| Corruption Aurora | 5 min | 15 min |
| Perte région primaire | < 1 min (Aurora Global) | ~30 min (runbook semi-auto) |

SLO cible applicatif : **99.95% disponibilité** (error budget ≈ 21.9 min / mois).

## ⚠️ Disclaimer

Projet de **design & démonstration**. Le code Terraform n'a pas été appliqué sur un compte AWS réel — il est produit pour illustrer les patterns attendus au niveau senior/architecte cloud. Les choix (AZ, CIDR, instance classes, versions) sont ceux qu'on ferait en vraie production mais nécessitent adaptation au contexte cible (budget, conformité, volume).

## 📝 Licence

[MIT](LICENSE) — libre d'utilisation pour inspiration et adaptation.

## 👤 Auteur & contributions

Architecture conçue, modélisée et documentée par **Pierre-Marie Esposito** pour **Inforconsult**.

Le travail a été accéléré par l'assistance des IA génératives **ChatGPT** (OpenAI) et **Claude** (Anthropic) pour le prototypage Terraform, la rédaction technique et la génération des schémas Mermaid. L'ensemble des choix d'architecture, arbitrages et validations restent ceux de l'auteur.

---
*Infrastructure-as-Code : Terraform · Schémas : Mermaid · Rendu SVG · Copilotage IA.*
