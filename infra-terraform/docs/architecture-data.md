# 3️⃣ Data layer — Aurora, Redis, MSK, S3, DynamoDB

Topologie des stores persistants. Tous sont multi-AZ, chiffrés KMS, et placés dans les Private-Data subnets (sauf les services régionaux S3/DDB accessibles via VPC Endpoint).

## 3.1 — Vue d'ensemble

```mermaid
flowchart LR
  classDef app  fill:#c7d2fe,stroke:#4338ca,color:#000
  classDef data fill:#fbcfe8,stroke:#9d174d,color:#000
  classDef mgd  fill:#fce7f3,stroke:#be185d,color:#000

  PODS[Microservices Pods]:::app

  subgraph VPCDATA["Private-Data subnets (3 AZ)"]
    direction TB
    PROXY[RDS Proxy<br/>connection pooling]:::data
    AURORA[(Aurora PostgreSQL 16<br/>1 writer + 2 readers<br/>Multi-AZ)]:::data
    REDIS[(ElastiCache Redis 7<br/>3 shards × 2 replicas<br/>TLS + AUTH)]:::data
    MSK[(Amazon MSK<br/>3 brokers Kafka<br/>RF=3)]:::data
  end

  subgraph REGIONAL["Regional managed (accès via VPC Endpoint)"]
    direction TB
    S3[(S3 buckets<br/>SSE-KMS + versioning<br/>+ lifecycle + CRR)]:::mgd
    DDB[(DynamoDB<br/>Global Tables<br/>PITR + streams)]:::mgd
  end

  PODS -->|5432 TLS<br/>IAM auth| PROXY --> AURORA
  PODS -->|6379 TLS + AUTH| REDIS
  PODS -->|9094 TLS| MSK
  PODS -->|HTTPS| S3
  PODS -->|HTTPS| DDB
```

## 3.2 — Aurora PostgreSQL (détail)

```mermaid
flowchart TB
  classDef app  fill:#c7d2fe,stroke:#4338ca,color:#000
  classDef data fill:#fbcfe8,stroke:#9d174d,color:#000
  classDef sec  fill:#fee2e2,stroke:#b91c1c,color:#000

  PODS[Pods EKS]:::app
  SM[Secrets Manager<br/>dbadmin credentials<br/>rotation 90j]:::sec
  PROXY[RDS Proxy<br/>pool 90%<br/>require_tls = 1]:::data

  subgraph CLUSTER["Aurora cluster (Multi-AZ)"]
    direction LR
    WRITER[(Writer<br/>AZ-a<br/>db.r6g.xlarge)]:::data
    R1[(Reader 1<br/>AZ-b)]:::data
    R2[(Reader 2<br/>AZ-c)]:::data
  end

  STORAGE[(Aurora distributed storage<br/>6 copies across 3 AZ<br/>auto-heal + backtrack 72h)]:::data

  PODS --> PROXY
  PROXY -. secret .-> SM
  PROXY --> WRITER
  PROXY --> R1
  PROXY --> R2
  WRITER --> STORAGE
  R1 --> STORAGE
  R2 --> STORAGE

  BACKUP[(Automated snapshots<br/>35j + PITR)]:::data
  STORAGE -.continuous.-> BACKUP
```

- Engine : PostgreSQL 16.4, `rds.force_ssl=1`, `pgaudit` enabled
- Auth : IAM DB auth + Secrets Manager (pas de password applicatif en clair)
- Monitoring : Performance Insights (7j free) + Enhanced Monitoring 15s
- Backups : 35j retention + cross-region copy via AWS Backup

## 3.3 — ElastiCache Redis (cluster mode)

```mermaid
flowchart TB
  classDef app  fill:#c7d2fe,stroke:#4338ca,color:#000
  classDef data fill:#fbcfe8,stroke:#9d174d,color:#000

  PODS[Pods EKS]:::app

  subgraph CLUSTER["Redis replication group — cluster mode enabled"]
    direction LR
    subgraph S1["Shard 1 (slots 0-5460)"]
      P1[Primary AZ-a]:::data
      R1a[Replica AZ-b]:::data
      R1b[Replica AZ-c]:::data
    end
    subgraph S2["Shard 2 (slots 5461-10922)"]
      P2[Primary AZ-b]:::data
      R2a[Replica AZ-a]:::data
      R2b[Replica AZ-c]:::data
    end
    subgraph S3["Shard 3 (slots 10923-16383)"]
      P3[Primary AZ-c]:::data
      R3a[Replica AZ-a]:::data
      R3b[Replica AZ-b]:::data
    end
  end

  PODS -->|Cluster aware client<br/>6379 TLS + AUTH| CLUSTER

  SNAP[(Daily snapshots<br/>7j retention<br/>export S3)]
  CLUSTER -.-> SNAP
```

- `automatic_failover_enabled=true` — promotion replica < 30s
- `at_rest_encryption_enabled=true` + KMS CMK
- `transit_encryption_enabled=true` + `auth_token` via Secrets Manager
- Usage : session store, rate limiting, cache lecture (cache-aside)

## 3.4 — MSK (Kafka managé)

```mermaid
flowchart LR
  classDef app  fill:#c7d2fe,stroke:#4338ca,color:#000
  classDef data fill:#fbcfe8,stroke:#9d174d,color:#000
  classDef ext  fill:#e5e7eb,stroke:#374151,color:#000

  PRODUCER[Producer pods<br/>order-service<br/>payment-service]:::app
  CONSUMER[Consumer pods<br/>notification-worker<br/>analytics-ingester]:::app

  subgraph MSK["MSK cluster — RF=3, min.insync.replicas=2"]
    direction TB
    B1[Broker 1<br/>AZ-a]:::data
    B2[Broker 2<br/>AZ-b]:::data
    B3[Broker 3<br/>AZ-c]:::data
    B1 <--> B2 <--> B3
  end

  SR[Glue Schema Registry<br/>Avro + compat checks]:::ext
  TIER[MSK Tiered Storage<br/>long retention S3]:::ext

  PRODUCER -->|9094 TLS<br/>ACLs IAM| MSK
  MSK -->|9094 TLS| CONSUMER
  PRODUCER -.schema lookup.-> SR
  CONSUMER -.schema lookup.-> SR
  MSK -.cold tier.-> TIER
```

- Version : Kafka 3.7 (MSK latest), mTLS + IAM ACLs
- Usage : event sourcing, CDC Debezium, fan-out asynchrone
- Tiered Storage activé pour rétention > 7j sans coût broker

## 3.5 — S3 & DynamoDB (regional)

```mermaid
flowchart LR
  classDef mgd  fill:#fce7f3,stroke:#be185d,color:#000
  classDef sec  fill:#fee2e2,stroke:#b91c1c,color:#000

  subgraph S3B["S3 buckets (par domaine)"]
    direction TB
    UP[user-uploads<br/>SSE-KMS]:::mgd
    EXP[exports<br/>+ lifecycle Glacier]:::mgd
    ART[artifacts<br/>build outputs]:::mgd
    BAK[backups<br/>Object Lock Compliance]:::mgd
    LOG[logs<br/>long term 7y]:::mgd
  end

  CRR[S3 Replication<br/>→ eu-central-1]:::mgd
  KMS[KMS CMK per bucket<br/>rotation annuelle]:::sec

  S3B -.encrypt.-> KMS
  S3B -.CRR.-> CRR

  subgraph DDBT["DynamoDB tables"]
    direction TB
    SESS[sessions<br/>TTL 24h]:::mgd
    IDEMP[idempotency-keys<br/>TTL 48h]:::mgd
    FLAGS[feature-flags]:::mgd
  end

  STREAM[DynamoDB Streams<br/>→ Lambda]:::mgd
  GT[Global Tables<br/>→ eu-central-1]:::mgd

  DDBT --> STREAM
  DDBT -.replication.-> GT
```

## 3.6 — Synthèse HA/Backup

| Store | HA intra-region | Backup | RPO | RTO |
|---|---|---|---|---|
| Aurora | Multi-AZ + Global DB | 35j snapshots + continuous PITR | 1s (global) / 5min (local) | 1-5 min |
| Redis | 3 shards × 2 replicas cross-AZ | Snapshots quotidiens S3 | 1h | 5 min (cache reconstruit) |
| MSK | RF=3, min.isr=2 | Tiered Storage S3 + MirrorMaker2 DR | 0 (réplication synchrone) | Automatique |
| S3 | 11×9 intra-region | Versioning + CRR + Object Lock | 15 min | Immédiat |
| DynamoDB | Multi-AZ natif | PITR 35j + daily export S3 | 5s | < 1 min |
