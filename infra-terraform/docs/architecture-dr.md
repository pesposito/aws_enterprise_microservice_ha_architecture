# 7️⃣ DR / Multi-region — Pilot Light eu-central-1 *(bonus)*

Stratégie **Pilot Light** : région secondaire en chauffe minimale, infra Terraform appliquée, données répliquées en continu. Scale-up à la demande via Karpenter.

## 7.1 — Vue d'ensemble multi-region

```mermaid
flowchart LR
  classDef prim fill:#ddd6fe,stroke:#6d28d9,color:#000
  classDef dr   fill:#f1f5f9,stroke:#475569,color:#000,stroke-dasharray:5 5
  classDef ext  fill:#e5e7eb,stroke:#374151,color:#000
  classDef edge fill:#ffe8cc,stroke:#d97706,color:#000

  USER([Users]):::ext
  R53[Route 53<br/>health checks + failover record]:::edge

  subgraph PRIM["Primary — eu-west-3"]
    direction TB
    CF1[CloudFront + WAF]:::prim
    ALB1[ALB prod]:::prim
    EKS1[EKS full scale<br/>Karpenter]:::prim
    AURORA1[(Aurora writer<br/>+ readers)]:::prim
    S31[(S3 buckets)]:::prim
    DDB1[(DynamoDB)]:::prim
    SM1[Secrets Manager]:::prim
    ECR1[(ECR)]:::prim
  end

  subgraph DR_R["DR — eu-central-1 (pilot light)"]
    direction TB
    CF2[CloudFront alternate]:::dr
    ALB2[ALB prêt<br/>scale 0 pods]:::dr
    EKS2[EKS minimal<br/>control plane + 1 node system<br/>Karpenter scale on-demand]:::dr
    AURORA2[(Aurora Global<br/>replica read-only)]:::dr
    S32[(S3 CRR target)]:::dr
    DDB2[(DynamoDB<br/>Global Tables replica)]:::dr
    SM2[Secrets Manager<br/>replica MRK]:::dr
    ECR2[(ECR replication)]:::dr
  end

  USER --> R53
  R53 -->|primary| CF1 --> ALB1 --> EKS1
  R53 -.failover.-> CF2 --> ALB2 --> EKS2

  AURORA1 ==>|Global DB<br/>async < 1s| AURORA2
  S31 ==>|CRR| S32
  DDB1 ==>|Global Tables| DDB2
  SM1 ==>|MRK replica| SM2
  ECR1 ==>|replication| ECR2
```

## 7.2 — Stratégie par composant

```mermaid
flowchart LR
  classDef same fill:#dcfce7,stroke:#15803d,color:#000
  classDef warm fill:#fef9c3,stroke:#a16207,color:#000
  classDef cold fill:#fee2e2,stroke:#b91c1c,color:#000

  subgraph ACTIVE["Active-Active"]
    DDB[DynamoDB Global Tables]:::same
    S3[S3 CRR bidirectionnel]:::same
    R53REC[Route 53 records]:::same
  end

  subgraph WARM["Warm standby"]
    AUR[Aurora Global DB<br/>replica read-only<br/>promotable]:::warm
    SMR[Secrets Manager replica]:::warm
    ECRR[ECR replication]:::warm
  end

  subgraph PILOT["Pilot light"]
    EKS[EKS cluster minimal<br/>manifests GitOps prêts]:::warm
    ALBS[ALB provisionné mais non-servi]:::warm
  end

  subgraph COLD["Cold"]
    VELERO[Velero backups<br/>restore on-demand]:::cold
  end
```

## 7.3 — Bascule (runbook synthétique)

```mermaid
flowchart TB
  classDef step fill:#dbeafe,stroke:#1d4ed8,color:#000
  classDef dec  fill:#fef9c3,stroke:#a16207,color:#000
  classDef crit fill:#fee2e2,stroke:#b91c1c,color:#000

  DECL[Incident déclaré<br/>eu-west-3 KO]:::crit
  ASSESS{Type de panne ?}:::dec
  AZ[Perte d'1 AZ]:::step
  REG[Perte région]:::step

  AZ --> AUTO[Aucune action<br/>failover auto intra-region]:::step

  REG --> P1[1. Confirm avec AWS Service Health]:::step
  P1 --> P2[2. Promote Aurora Global<br/>→ writer eu-central-1<br/>~1 min CLI/Console]:::step
  P2 --> P3[3. Argo scale-up<br/>deployments prod sur EKS DR<br/>Karpenter provisions ~3 min]:::step
  P3 --> P4[4. Route 53 failover auto<br/>health check sur ALB primary KO]:::step
  P4 --> P5[5. Vérifier secrets<br/>MRK decrypt OK en DR]:::step
  P5 --> P6[6. Communication<br/>status page + clients]:::step
  P6 --> DONE[Traffic 100% DR<br/>RTO ~30 min]:::step
```

## 7.4 — RTO / RPO par scénario

| Scénario | RPO | RTO | Automatique ? |
|---|---|---|---|
| Perte pod | 0 | < 30s | ✅ K8s + Istio retry |
| Perte node | 0 | < 2 min | ✅ Karpenter replace |
| Perte AZ | 0 | < 2 min | ✅ ALB + Aurora failover |
| Corruption Aurora | 5 min | 15 min | ⚠️ PITR manuel |
| Perte région | < 1 min (Global DB) | ~30 min | ⚠️ Runbook semi-auto |
| Compromission cluster | — | 2-4h | ❌ Re-bootstrap depuis Velero |

## 7.5 — Testing (Chaos Engineering)

```mermaid
flowchart LR
  classDef test fill:#fef9c3,stroke:#a16207,color:#000
  classDef tool fill:#dbeafe,stroke:#1d4ed8,color:#000

  subgraph CAL["Calendrier GameDay trimestriel"]
    Q1[Q1: AZ failure drill]:::test
    Q2[Q2: Region failover full test]:::test
    Q3[Q3: Aurora corruption + PITR]:::test
    Q4[Q4: Cluster re-bootstrap Velero]:::test
  end

  subgraph TOOLS["Outils"]
    FIS[AWS Fault Injection Simulator]:::tool
    LITMUS[LitmusChaos K8s]:::tool
    VEL[Velero restore test]:::tool
  end

  CAL --> TOOLS
```

- **Principe** : mesurer RTO/RPO réels vs. cibles à chaque exercice
- **Scoping** : staging d'abord, prod en fenêtre planifiée avec runbook validé
- **Post-mortem** : systématique, mise à jour des runbooks + alertes

## 7.6 — Coût du DR

| Composant | Coût additionnel vs. primaire | Justification |
|---|---|---|
| Aurora Global secondary | ~25% (1 reader idle) | RPO < 1s vs. backup/restore heures |
| DynamoDB Global Tables | ~50% (replicated writes) | Active-active, 0 RTO |
| S3 CRR | ~15% (stockage + transit) | 11×9 durabilité régionale insuffisante pour critiques |
| EKS DR cluster | ~5% (control plane + 1 node) | Pilot light, pas de pods idle |
| KMS MRK | négligeable | Essentiel pour décrypter en DR |
| **Total DR** | **~20-30%** de l'infra primaire | ROI justifié par SLA client 99.95% |
