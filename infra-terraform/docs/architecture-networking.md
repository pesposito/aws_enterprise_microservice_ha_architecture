# 2️⃣ Networking — VPC, subnets, NAT, VPC Endpoints

VPC production `10.0.0.0/16` sur 3 AZ (eu-west-3a/b/c). Organisation par tiers :
- **Public** (IGW-routé) : ALB, NAT Gateways
- **Private-App** (NAT-routé) : nodes EKS, pods
- **Private-Data** (pas de route default) : Aurora, Redis, MSK

## 2.1 — Topologie VPC par AZ

Les 3 AZ sont alignées horizontalement (1 colonne = 1 AZ). Les tiers s'empilent verticalement.

```mermaid
flowchart TB
  classDef pub   fill:#fde68a,stroke:#b45309,color:#000
  classDef app   fill:#c7d2fe,stroke:#4338ca,color:#000
  classDef data  fill:#fbcfe8,stroke:#9d174d,color:#000
  classDef ext   fill:#e5e7eb,stroke:#374151,color:#000

  Internet((Internet)):::ext
  IGW[Internet Gateway]:::ext
  Internet --> IGW

  subgraph VPC["Production VPC 10.0.0.0/16 — eu-west-3"]

    subgraph PUB["Public tier — 3 AZ"]
      direction LR
      PUBa["AZ-a<br/>10.0.0.0/24<br/>NAT GW a • ALB ENI"]:::pub
      PUBb["AZ-b<br/>10.0.1.0/24<br/>NAT GW b • ALB ENI"]:::pub
      PUBc["AZ-c<br/>10.0.2.0/24<br/>NAT GW c • ALB ENI"]:::pub
    end

    subgraph APP["Private-App tier — 3 AZ"]
      direction LR
      APPa["AZ-a<br/>10.0.16.0/20<br/>EKS nodes a<br/>Istio ztunnel"]:::app
      APPb["AZ-b<br/>10.0.32.0/20<br/>EKS nodes b<br/>Istio ztunnel"]:::app
      APPc["AZ-c<br/>10.0.48.0/20<br/>EKS nodes c<br/>Istio ztunnel"]:::app
    end

    subgraph DATA["Private-Data tier — 3 AZ"]
      direction LR
      DATAa["AZ-a<br/>10.0.64.0/22<br/>Aurora writer<br/>Redis shard-1<br/>MSK broker-1"]:::data
      DATAb["AZ-b<br/>10.0.68.0/22<br/>Aurora reader-1<br/>Redis shard-2<br/>MSK broker-2"]:::data
      DATAc["AZ-c<br/>10.0.72.0/22<br/>Aurora reader-2<br/>Redis shard-3<br/>MSK broker-3"]:::data
    end
  end

  IGW --> PUBa
  IGW --> PUBb
  IGW --> PUBc

  PUBa --> APPa
  PUBb --> APPb
  PUBc --> APPc

  APPa --> DATAa
  APPb --> DATAb
  APPc --> DATAc

  APPa -. mTLS Istio .- APPb
  APPb -. mTLS Istio .- APPc
  DATAa -. Aurora + MSK replication .- DATAb
  DATAb -. Aurora + MSK replication .- DATAc
```

## 2.2 — VPC Endpoints (trafic AWS API sans NAT)

```mermaid
flowchart LR
  classDef app   fill:#c7d2fe,stroke:#4338ca,color:#000
  classDef vpce  fill:#bae6fd,stroke:#0369a1,color:#000
  classDef aws   fill:#fce7f3,stroke:#be185d,color:#000

  subgraph VPC["VPC Private-App subnets"]
    PODS[Pods EKS]:::app
  end

  subgraph VPCE["VPC Endpoints"]
    direction TB
    GW["Gateway Endpoints<br/>(gratuits, route table)"]:::vpce
    IF["Interface Endpoints<br/>(ENI + SG, payants)"]:::vpce
  end

  subgraph AWS["AWS services régionaux"]
    direction LR
    S3[(S3)]:::aws
    DDB[(DynamoDB)]:::aws
    ECR[(ECR api/dkr)]:::aws
    STS[(STS)]:::aws
    SM[(Secrets Manager)]:::aws
    KMS[(KMS)]:::aws
    LOGS[(CloudWatch Logs)]:::aws
    SSM[(SSM + Messages)]:::aws
    SQS[(SQS)]:::aws
    SNS[(SNS)]:::aws
    ELB[(ELB API)]:::aws
    EKSAPI[(EKS API)]:::aws
  end

  PODS --> GW --> S3
  GW --> DDB
  PODS --> IF --> ECR
  IF --> STS
  IF --> SM
  IF --> KMS
  IF --> LOGS
  IF --> SSM
  IF --> SQS
  IF --> SNS
  IF --> ELB
  IF --> EKSAPI
```

## 2.3 — Routing tables par tier

| Tier | Route par défaut | Autres routes | Commentaire |
|---|---|---|---|
| Public | `0.0.0.0/0` → IGW | — | Pas d'IP publique auto-assignée ; ALB uniquement |
| Private-App | `0.0.0.0/0` → NAT GW local AZ | S3/DDB via Gateway Endpoint | 1 route table par AZ = NAT local (pas de cross-AZ) |
| Private-Data | **Aucune route default** | VPC Endpoints only | Isolation totale d'Internet |

## 2.4 — Flow Logs

- VPC Flow Logs → CloudWatch Log Group `/aws/vpc/<name>/flow-logs`
- Rétention 90j, chiffrement KMS
- Format étendu (srcaddr, dstaddr, ports, action, tcp_flags…)
- Exporté vers S3 pour conservation longue durée via Firehose
