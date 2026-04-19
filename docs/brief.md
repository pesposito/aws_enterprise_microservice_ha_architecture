Architecture AWS Entreprise — Plateforme Microservices HA
Contexte cible : plateforme SaaS B2B, ~200 microservices, traffic 10k RPS pic, SLO 99.95%, RTO 30min / RPO 5min, conformité SOC2/ISO27001.

1) Architecture globale par couches
1.1 Edge / DNS / CDN
Service	Rôle	Justification
Route 53	DNS autoritaire, health checks, routing policies (latency, failover, weighted)	Intégration IAM native, failover multi-region automatique vs. Cloudflare DNS
CloudFront	CDN global, TLS termination edge, static assets (S3 origin)	Latence < 50ms global, intégration S3/ALB/WAF, Origin Shield pour réduire coûts origine
AWS WAF v2	Protection L7 (OWASP Top 10, bot control, rate limiting) attaché à CloudFront + ALB	Managed rules AWS + Marketplace (F5, Fortinet) vs. appliance tierce
AWS Shield Advanced	Protection DDoS L3/L4/L7, DRT access, cost protection	Obligatoire pour production exposée ; SLA financier en cas d'attaque
ACM	Gestion certificats TLS (wildcard + SAN), rotation auto	Gratuit, intégré ALB/CloudFront, pas de gestion manuelle
1.2 Network
Voir §2 pour le design détaillé.

1.3 Security
Service	Rôle
IAM Identity Center (SSO)	Fédération Okta/AzureAD, permission sets par équipe
IAM Roles for Service Accounts (IRSA)	Mapping ServiceAccount K8s → IAM Role, zero static creds
AWS KMS	Clés CMK par environnement, rotation annuelle, grants par service
AWS Secrets Manager	Secrets BDD, API keys, rotation Lambda automatique
AWS Config + Security Hub	Compliance continue (CIS, PCI-DSS), dérive détectée
GuardDuty	Threat detection sur VPC Flow, DNS, CloudTrail, EKS audit logs
Inspector v2	Scan CVE images ECR + EC2, SBOM
Macie	Détection PII dans S3
1.4 Compute / Kubernetes
Amazon EKS (control plane managé multi-AZ) — voir §3.

1.5 Data layer
Voir §5.

1.6 Observability
Voir §6.

1.7 CI/CD
Voir §8.

1.8 Backup & DR
Voir §9.

2) Design réseau
2.1 VPC & CIDR
VPC Production : 10.0.0.0/16 (65k IPs)
VPC Staging : 10.10.0.0/16
VPC Shared Services (CI/CD, observability, bastion SSM) : 10.100.0.0/16
Interconnexion : AWS Transit Gateway (multi-VPC + on-prem via Direct Connect / Site-to-Site VPN)
2.2 Subnets (prod, 3 AZ : eu-west-3a/b/c)
Type	CIDR	Rôle	Routing
Public	10.0.0.0/24, 10.0.1.0/24, 10.0.2.0/24	ALB, NAT GW, bastion (si requis)	→ IGW
Private App (EKS workers)	10.0.16.0/20, 10.0.32.0/20, 10.0.48.0/20	Pods EKS, nodes Karpenter	→ NAT GW
Private Data	10.0.64.0/22, 10.0.68.0/22, 10.0.72.0/22	RDS, ElastiCache, MSK	Pas de route default, VPC Endpoints uniquement
Isolated / TGW	10.0.96.0/24 par AZ	Attachement TGW	
2.3 Internet & sortants
Internet Gateway (1) attaché au VPC
3 NAT Gateways (1/AZ) pour HA — pas un seul NAT (SPOF + cross-AZ fees)
VPC Endpoints (Gateway : S3, DynamoDB ; Interface : ECR, STS, Secrets Manager, KMS, Logs, SSM, SQS, SNS) → évite trafic NAT pour AWS APIs (économie + sécurité)
2.4 Load Balancers
ALB public (internet-facing) dans subnets publics → Ingress Controller EKS
NLB interne pour gRPC / protocoles TCP non-HTTP (MSK clients externes, services inter-VPC)
ALB interne pour services privés (admin, back-office)
2.5 Flux réseau principaux

Client → Route53 → CloudFront (+WAF) → ALB public → Ingress NGINX/ALB Controller → Pod EKS
Pod EKS → VPC Endpoint → S3/ECR/Secrets Manager (pas de NAT)
Pod EKS → Security Group RDS → RDS Aurora (subnet Data)
Pod EKS → ElastiCache Redis (subnet Data)
Pod EKS → MSK brokers (subnet Data)
CI/CD VPC → TGW → Prod VPC (deploy only, SG restrictif)
3) Architecture EKS
3.1 Cluster
EKS 1.31 (N-1 du latest), control plane private endpoint + public restreint CIDR corp
API audit logs → CloudWatch Logs (90j) + S3 (7 ans)
Add-ons managés : VPC CNI (prefix delegation activé), CoreDNS, kube-proxy, EBS CSI, EFS CSI, Pod Identity Agent
3.2 Node groups
Groupe	Type	Rôle	Scaling
system	Managed NG, m6i.large, 3 nodes (1/AZ)	CoreDNS, ingress, observability agents, karpenter controller	Fixed
platform	Karpenter NodePool (on-demand, m6i/c6i)	Services critiques (auth, payment)	Karpenter
apps	Karpenter NodePool (mixed Spot/OnDemand 70/30, graviton privilégié)	Microservices stateless	Karpenter
batch	Karpenter NodePool (Spot only, instances large)	Jobs, workers asynchrones	Karpenter, consolidation agressive
Pourquoi Karpenter vs Cluster Autoscaler : provisioning < 60s vs 3-5min, bin-packing supérieur, support natif Spot + consolidation, moins de groups ASG à maintenir.

3.3 Ingress
AWS Load Balancer Controller → ALB par Ingress (ou mutualisé via alb.ingress.kubernetes.io/group.name)
Ingress NGINX uniquement si besoin features avancées (auth, rewrite complexes) — sinon ALB suffit
ExternalDNS → synchronise Ingress hosts vers Route53
3.4 Service mesh : Istio (ambient mode)
Justification Istio vs Linkerd : écosystème plus large, VirtualService/DestinationRule pour canary natif avec Argo Rollouts, compatibilité multi-cluster. Ambient mode = moins d'overhead qu'sidecar.

Fournit :

mTLS automatique (Zero Trust inter-pods)
AuthorizationPolicy (least privilege L7)
Traffic splitting (canary 5%/95%)
Retries, circuit breakers, timeouts déclaratifs
Traces OTel exportés
3.5 Secrets
External Secrets Operator (ESO) avec ClusterSecretStore → AWS Secrets Manager
IRSA sur le SA ESO, KMS CMK dédiée
Refresh interval 1h, reloader pour recharger pods sur rotation
3.6 Stratégies de déploiement
Argo Rollouts pour canary progressif piloté par métriques Prometheus (analysis templates : error rate, p95 latency)
Blue/Green pour services stateful ou changements breaking (DB migrations)
Rolling par défaut pour services stateless standards
Feature flags (LaunchDarkly ou AWS AppConfig) pour découpler release/deploy
3.7 Governance
OPA Gatekeeper ou Kyverno : policies (no :latest, runAsNonRoot, resources requests obligatoires, registres ECR whitelistés)
Falco : runtime security, alertes SNS → Slack/PagerDuty
NetworkPolicies (Cilium) : deny-all par défaut, flux explicites namespace-à-namespace
4) Design microservices
4.1 Communication
Pattern	Techno	Cas d'usage
Synchrone external	REST/JSON via ALB + API Gateway (rate limit, API keys partenaires)	Frontend, partenaires B2B
Synchrone interne	gRPC sur HTTP/2 via Istio	Latence critique, streaming
Asynchrone queue	SQS (FIFO si ordre requis)	Commandes, retry exponentiel, DLQ obligatoire
Pub/Sub	SNS fan-out → SQS consumers	Notifications multi-abonnés
Event bus	EventBridge (routing avec règles, schema registry)	Intégrations SaaS tiers, orchestration cross-domain
Streaming haut débit	MSK (Kafka) 3 brokers multi-AZ	Event sourcing, CDC Debezium, > 10k msg/s
Pourquoi MSK vs Kinesis : écosystème Kafka (Connect, Schema Registry Confluent, KStreams), portabilité, ordering par partition fort. Kinesis retenu pour ingestion pure (IoT, logs) sans besoin Kafka.

4.2 API Gateway
Amazon API Gateway (HTTP API) devant ALB pour APIs publiques externes (partenaires) : throttling par clé, usage plans, JWT authorizer Cognito.
Pour l'API interne orientée frontend : CloudFront → ALB → Istio IngressGateway (meilleur contrôle + coût).
4.3 Authentification
Amazon Cognito User Pools pour users end-client (OAuth2/OIDC, MFA)
IAM Identity Center pour operators
JWT validé par Istio RequestAuthentication
5) Data layer
5.1 Relationnel : Aurora PostgreSQL 16
Cluster 1 writer + 2 readers multi-AZ
Aurora Global Database (région secondaire eu-central-1) — RPO < 1s, failover < 1min
Storage auto-scaling, backtrack 72h
Performance Insights activé, logs pgaudit → CloudWatch
Chiffrement KMS, IAM database authentication
RDS Proxy devant Aurora pour pooling (évite saturation connexions depuis EKS/Lambda)
5.2 NoSQL : DynamoDB
Tables : sessions, feature flags, idempotency keys
On-demand capacity ou provisioned + auto-scaling selon profil
Global Tables multi-region pour données critiques
PITR activé (35j), DynamoDB Streams → Lambda pour events
5.3 Cache : ElastiCache Redis 7 (cluster mode)
3 shards × 2 replicas multi-AZ
AUTH + TLS in-transit + at-rest
Usage : session store, rate limiting, cache lecture (patterns cache-aside)
5.4 Stockage objet : S3
Buckets séparés par domaine (user-uploads, exports, artifacts, logs, backups)
Versioning + Object Lock (mode Compliance) pour buckets backup
Lifecycle : Standard → IA (30j) → Glacier IR (90j) → Glacier Deep (365j)
SSE-KMS avec CMK par bucket
Access Points + Block Public Access compte-level
S3 Replication cross-region pour DR
5.5 Search : OpenSearch Service (si recherche full-text)
3 data nodes + 3 master dedicated multi-AZ
UltraWarm pour logs anciens
5.6 Stratégie HA/Backup synthèse
Store	HA	Backup	RPO	RTO
Aurora	Multi-AZ + Global DB	Snapshots automatiques 35j + continuous	1s (global) / 5min (local)	1-5 min
DynamoDB	Multi-AZ natif	PITR 35j + export S3 quotidien	5s	< 1 min
Redis	Multi-AZ + replicas	Snapshots quotidiens S3	1h	5 min (cache reconstruit)
S3	11×9 intra-region	Versioning + CRR	15min	Immédiat
MSK	Replication factor 3	MSK Tiered Storage + backup via MirrorMaker2	0 (réplication)	Auto
6) Observabilité
6.1 Logs
Fluent Bit DaemonSet → CloudWatch Logs (court terme, 30j) + S3 (long terme via Firehose)
Grafana Loki (self-hosted sur EKS, backend S3) pour requêtage LogQL low-cost
Structured logging JSON obligatoire (correlation ID, trace ID injectés)
6.2 Métriques
Amazon Managed Prometheus (AMP) : scrape via Prometheus agent (remote_write)
Node Exporter, kube-state-metrics, cAdvisor, Istio metrics, custom app /metrics
CloudWatch Metrics pour services managés AWS (RDS, ALB, SQS…)
Amazon Managed Grafana (AMG) : dashboards unifiés (Prom + CW + X-Ray)
6.3 Tracing
OpenTelemetry Collector DaemonSet → AWS X-Ray (+ Tempo optionnel)
Instrumentation auto (Java agent, Node SDK) + propagation W3C TraceContext via Istio
6.4 Alerting
Alertmanager (AMP Alert Manager managé) → SNS → PagerDuty (P1/P2) + Slack (P3/P4)
SLO-based alerts (burn rate multi-window, Google SRE approach) plutôt que seuils naïfs
Runbooks liés dans chaque alerte
6.5 Dashboards clés
USE (Utilization/Saturation/Errors) par node
RED (Rate/Errors/Duration) par service
Business KPIs (signups, transactions)
7) Sécurité
7.1 IAM
Organisation AWS multi-comptes : prod, staging, dev, shared-services, security, log-archive, sandbox (Control Tower)
SCP au niveau OU : deny régions non-EU, deny désactivation CloudTrail/GuardDuty, deny root user
Permissions boundaries sur rôles développeurs
Rotation access keys interdite → SSO + IRSA partout
CloudTrail org-wide → compte log-archive (bucket Object Lock)
7.2 Security Groups / NACL
Principe deny-all + rules explicites
SG par tier : sg-alb, sg-eks-nodes, sg-rds, sg-redis, sg-msk
Références SG-to-SG (pas de CIDR hardcodés)
NACL : anti-spoof basique, DROP ports admin depuis Internet
7.3 WAF + Shield
WAF rules : AWS Managed (Core, KnownBadInputs, SQLi, Linux), Bot Control, rate-based 2000 req/5min/IP, geo-blocking si applicable
Shield Advanced + DRT runbook
7.4 Accès admin
Zéro bastion EC2 → AWS Systems Manager Session Manager (IAM + MFA + logs S3)
EKS API via SSO + aws eks update-kubeconfig + SG CIDR corp
RDS : pas d'accès direct humain ; tunnels via SSM port-forwarding pour DBA
7.5 Encryption
At rest : KMS CMK par domaine (CustomerManaged), key policy stricte, rotation annuelle auto
In transit : TLS 1.2+ partout (ALB, Aurora, Redis, MSK), mTLS inter-pods (Istio)
Envelope encryption pour données sensibles applicatives (DEK par tenant)
Secrets Manager rotation 90j max
7.6 Supply chain
ECR scan on push (Inspector v2) + signature images Cosign / Sigstore
Kyverno policy : verifyImages avec clé publique Cosign
SBOM généré au build (Syft), stocké dans S3
8) CI/CD
8.1 Pipeline (GitHub Actions + ArgoCD — GitOps)

Developer push PR
  ↓
GitHub Actions (self-hosted runners ARC sur EKS, auto-scale Karpenter)
  ├─ Lint + Unit tests
  ├─ Build image multi-arch (buildx, cache S3)
  ├─ SAST (Semgrep, SonarQube)
  ├─ SCA (Snyk / Trivy fs)
  ├─ Image scan (Trivy image + Inspector)
  ├─ Sign image (Cosign, keyless OIDC)
  ├─ Push ECR
  └─ Update Helm values → bump dans repo GitOps (PR auto)
  ↓
Repo GitOps (env/prod/values.yaml modifié via PR)
  ↓ merge après review
ArgoCD (sur chaque cluster) sync automatique
  ├─ Argo Rollouts exécute canary
  ├─ Analysis Prometheus (error rate, latency)
  ├─ Promote ou auto-rollback
  └─ Notification Slack
8.2 Justifications
GitHub Actions vs GitLab/CodePipeline : si code déjà sur GitHub, intégration OIDC → AWS sans creds statiques, écosystème actions massif. CodePipeline retenu si contrainte tout-AWS.
ArgoCD vs Flux : UI riche, ApplicationSets pour multi-cluster, Argo Rollouts cohérent.
Helm vs Kustomize : Helm pour charts tiers, Kustomize overlays pour nos services (meilleure lisibilité des diff par env).
8.3 Environnements
dev : auto-deploy sur merge main
staging : auto-deploy, tests E2E Playwright
prod : deploy sur tag vX.Y.Z, approbation manuelle (Environments GitHub)
9) Disaster Recovery & Résilience
9.1 Stratégie : Pilot Light multi-region (eu-west-3 primaire, eu-central-1 DR)
Composant	Stratégie DR
Route 53	Health check + failover record vers CloudFront DR
EKS DR	Cluster minimal (control plane + 1 node system), infra Terraform appliquée ; nodes scalent via Karpenter au failover
Images	ECR cross-region replication
GitOps	ArgoCD DR pointe sur même repo, apps prêtes mais scale 0
Aurora	Global Database, failover manuel documenté
DynamoDB	Global Tables
S3	Cross-Region Replication (CRR) + versioning
Secrets	Secrets Manager replica multi-region
KMS	Multi-Region Keys
9.2 Multi-AZ (intra-region, obligatoire)
Chaque tier (EKS nodes, RDS, Redis, MSK, NAT GW, ALB) répliqué sur 3 AZ. Tolérance perte 1 AZ sans dégradation.

9.3 Backups
AWS Backup plan org-wide (RDS, EBS, DynamoDB, EFS, S3) → vault KMS, cross-region copy, rétention 35j/1an/7ans selon tier
Velero pour EKS (manifests + PV snapshots) → bucket S3 DR region
Chaos Engineering : AWS Fault Injection Simulator (AZ down, RDS failover, pod kill) en jeu de GameDays trimestriels
9.4 RTO / RPO cibles
Scénario	RPO	RTO
Perte d'un pod	0	< 30s (Istio retry + readiness)
Perte d'une AZ	0	< 2 min (LB re-route)
Corruption Aurora	5 min	15 min (PITR)
Perte région complète	< 1 min (Global DB)	30 min (failover Route53 + scale EKS DR)
10) Terraform
10.1 Organisation repo (monorepo infra)

infra-terraform/
├── modules/
│   ├── network/              # VPC, subnets, TGW, endpoints, NAT
│   ├── security/             # IAM baseline, KMS, Security Hub, GuardDuty
│   ├── eks/                  # Cluster, OIDC, addons managés
│   ├── eks-karpenter/        # NodePools, EC2NodeClass
│   ├── eks-platform/         # Ingress controller, ESO, ArgoCD, Istio (via Helm provider)
│   ├── data-aurora/
│   ├── data-dynamodb/
│   ├── data-redis/
│   ├── data-msk/
│   ├── observability/        # AMP, AMG, CW log groups
│   ├── cicd/                 # GitHub OIDC provider, ECR repos, ArgoCD bootstrap
│   └── edge/                 # Route53, CloudFront, WAF, ACM
├── envs/
│   ├── prod/
│   │   ├── eu-west-3/
│   │   │   ├── backend.tf   # s3 backend + dynamodb lock
│   │   │   ├── main.tf      # compose modules
│   │   │   └── terragrunt.hcl (optionnel)
│   │   └── eu-central-1/    # DR
│   ├── staging/
│   └── dev/
└── global/
    ├── organizations/        # AWS Orgs, SCPs, Control Tower customizations
    └── iam-identity-center/
10.2 State
S3 bucket tf-state-<org>-<region> : versioning, Object Lock, SSE-KMS, Block Public Access, logging
DynamoDB table tf-lock (PK LockID) pour state locking
1 state par env × region × layer (évite blast radius)
Terragrunt (recommandé) pour DRY entre envs
10.3 Bonnes pratiques
Versions pinning (required_version, required_providers ~>)
terraform fmt, validate, tflint, tfsec/checkov en CI
Atlantis ou Spacelift pour PR-based workflow avec plan review
Pas de count sur resources → for_each (évite destroy cascade)
Outputs explicites inter-modules via remote_state data source
Variables typées, validation blocks, pas de secrets dans tfvars (SOPS + KMS, ou AWS SSM Parameter)
Tagging strategy obligatoire (CostCenter, Owner, Env, DataClassification) via default_tags provider
11) Schéma d'architecture (spec pour diagram tool)
Orientation : horizontale, gauche → droite (User → Core → Data), observability en bas transverse.


┌──────────────────────────────────────────────────────────────────────────────────────────────┐
│ LAYER 0 - EDGE                                                                                │
│  [User] → [Route53] → [CloudFront + WAF + Shield] → (TLS termination)                         │
└──────────────────────────────────────┬───────────────────────────────────────────────────────┘
                                       │
┌──────────────────────────────────────▼───────────────────────────────────────────────────────┐
│ LAYER 1 - AWS ACCOUNT: prod-eu-west-3    VPC 10.0.0.0/16                                      │
│                                                                                               │
│  ┌───── AZ-a ──────────┐  ┌───── AZ-b ──────────┐  ┌───── AZ-c ──────────┐                    │
│  │ [Public Subnet]     │  │ [Public Subnet]     │  │ [Public Subnet]     │                    │
│  │   NAT-GW-a          │  │   NAT-GW-b          │  │   NAT-GW-c          │                    │
│  │   ALB node          │  │   ALB node          │  │   ALB node          │  ← Public ALB      │
│  └──────┬──────────────┘  └──────┬──────────────┘  └──────┬──────────────┘                    │
│         │                        │                        │                                    │
│  ┌──────▼──────────────┐  ┌──────▼──────────────┐  ┌──────▼──────────────┐                    │
│  │ [Private App]       │  │ [Private App]       │  │ [Private App]       │                    │
│  │                     │  │                     │  │                     │                    │
│  │   EKS Nodes         │  │   EKS Nodes         │  │   EKS Nodes         │                    │
│  │   (Karpenter)       │  │   (Karpenter)       │  │   (Karpenter)       │                    │
│  │   + Istio + Pods    │  │   + Istio + Pods    │  │   + Istio + Pods    │                    │
│  └──────┬──────────────┘  └──────┬──────────────┘  └──────┬──────────────┘                    │
│         │                        │                        │                                    │
│  ┌──────▼──────────────┐  ┌──────▼──────────────┐  ┌──────▼──────────────┐                    │
│  │ [Private Data]      │  │ [Private Data]      │  │ [Private Data]      │                    │
│  │  Aurora writer      │  │  Aurora reader      │  │  Aurora reader      │                    │
│  │  Redis shard-1      │  │  Redis shard-2      │  │  Redis shard-3      │                    │
│  │  MSK broker-1       │  │  MSK broker-2       │  │  MSK broker-3       │                    │
│  └─────────────────────┘  └─────────────────────┘  └─────────────────────┘                    │
│                                                                                               │
│  VPC Endpoints (S3/DDB Gateway ; ECR/STS/SM/KMS/Logs Interface)                               │
└───────────────────────────────────┬───────────────────────────────────────────────────────────┘
                                    │ Transit Gateway
             ┌──────────────────────┼──────────────────────┐
             │                      │                      │
┌────────────▼─────────┐  ┌─────────▼────────────┐  ┌──────▼─────────────────┐
│ shared-services VPC  │  │ security account     │  │ log-archive account    │
│  ArgoCD, Grafana,    │  │  GuardDuty master,   │  │  CloudTrail S3 vault   │
│  GitHub runners ARC  │  │  Security Hub, Config│  │  (Object Lock)         │
└──────────────────────┘  └──────────────────────┘  └────────────────────────┘

┌───────────────────────────────────────────────────────────────────────────────┐
│ DATA PLANE managed services (régional)                                         │
│  DynamoDB Global  |  S3 (+CRR)  |  Secrets Manager  |  KMS MRK  |  ECR        │
└───────────────────────────────────────────────────────────────────────────────┘

┌───────────────────────────────────────────────────────────────────────────────┐
│ DR REGION eu-central-1 : VPC pilot-light (EKS minimal, Aurora Global replica, │
│  S3 CRR target, Secrets Manager replica, ECR replication)                     │
└───────────────────────────────────────────────────────────────────────────────┘

┌───────────────────────────────────────────────────────────────────────────────┐
│ OBSERVABILITY (transverse) :                                                   │
│  Fluent Bit → CW Logs + Loki(S3) | OTel → X-Ray | Prom agent → AMP → AMG      │
│  Alertmanager → SNS → PagerDuty + Slack                                        │
└───────────────────────────────────────────────────────────────────────────────┘

┌───────────────────────────────────────────────────────────────────────────────┐
│ CI/CD : Dev → GitHub → Actions (ARC runners) → ECR + GitOps repo              │
│         → ArgoCD → Argo Rollouts (canary) → EKS prod                           │
└───────────────────────────────────────────────────────────────────────────────┘
Flux numérotés (pour le diagramme)
Client HTTPS → Route53 → CloudFront → WAF → ALB public
ALB → Target group IP → Pod Ingress Gateway Istio (Private App)
Pod → mTLS Istio → Pod service B
Pod → VPC Endpoint → S3/ECR/Secrets Manager
Pod → SG-RDS (5432) → Aurora writer via RDS Proxy
Pod → SG-Redis (6379 TLS) → Redis cluster
Pod → SG-MSK (9094 TLS) → MSK brokers
Aurora writer → réplication logique → Aurora Global (eu-central-1)
Fluent Bit/OTel → CW Logs / AMP / X-Ray
GitHub Actions → OIDC AssumeRole → ECR push → GitOps PR → ArgoCD sync
Synthèse décisionnelle (choix majeurs)
Décision	Alternative rejetée	Raison
EKS vs ECS Fargate	ECS	Écosystème K8s (Helm, operators), portabilité, service mesh, talent market
Karpenter vs Cluster Autoscaler	CA	Provisioning rapide, bin-packing, consolidation native
Aurora vs RDS PostgreSQL	RDS	Storage distribué, Global DB < 1s RPO, auto-scaling lecteurs
MSK vs Kinesis	Kinesis	Écosystème Kafka, ordering strict, CDC Debezium
ArgoCD vs Flux	Flux	UI, ApplicationSets, Rollouts, multi-cluster
Istio (ambient) vs Linkerd	Linkerd	Features avancées (AuthZ L7, multi-cluster), traffic mgmt granulaire
Transit Gateway vs VPC Peering	Peering	Scalabilité N VPC + on-prem, routing centralisé
SSM Session Manager vs Bastion EC2	Bastion	Pas d'instance à patcher, audit centralisé, IAM natif
Global Database vs backup/restore cross-region	Backup	RPO < 1s vs heures, failover automatisable
Architecture prête pour Terraform. Je peux détailler un module spécifique (ex: modules/eks, modules/network avec code HCL complet) si tu veux passer au niveau implémentation.