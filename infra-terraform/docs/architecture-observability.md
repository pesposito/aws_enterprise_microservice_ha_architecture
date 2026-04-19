# 5️⃣ Observability — logs / metrics / traces / alerting

Trois piliers + une voie d'alerting unifiée. Outils managés AWS (AMP, AMG, X-Ray, CloudWatch) + agents K8s (Fluent Bit, OTel collector, Prometheus agent).

## 5.1 — Vue d'ensemble (3 piliers → Grafana → Alerting)

```mermaid
flowchart LR
  classDef app   fill:#c7d2fe,stroke:#4338ca,color:#000
  classDef agent fill:#fef9c3,stroke:#a16207,color:#000
  classDef store fill:#dcfce7,stroke:#15803d,color:#000
  classDef viz   fill:#ddd6fe,stroke:#6d28d9,color:#000
  classDef alert fill:#fee2e2,stroke:#b91c1c,color:#000

  PODS[Microservices Pods<br/>structured logs<br/>+ OTel SDK<br/>+ /metrics endpoint]:::app

  subgraph AGENTS["Agents K8s (DaemonSets / Deployments)"]
    direction TB
    FB[Fluent Bit<br/>DaemonSet]:::agent
    OTEL[OpenTelemetry<br/>Collector]:::agent
    PROM[Prometheus agent<br/>remote_write]:::agent
  end

  subgraph STORES["Backends"]
    direction TB
    CW[CloudWatch Logs<br/>30j hot]:::store
    LOKI[Grafana Loki<br/>S3 backend<br/>LogQL]:::store
    XRAY[AWS X-Ray<br/>30j traces]:::store
    AMP[Amazon Managed<br/>Prometheus]:::store
    CWM[CloudWatch Metrics<br/>services managés AWS]:::store
  end

  AMG[Amazon Managed Grafana<br/>dashboards unifiés<br/>SSO auth]:::viz

  AM[Alertmanager AMP<br/>burn rate multi-window]:::alert
  SNS[SNS topic]:::alert
  PD[PagerDuty P1/P2]:::alert
  SLACK[Slack P3/P4]:::alert

  PODS -->|logs JSON| FB --> CW
  FB --> LOKI
  PODS -->|traces OTLP| OTEL --> XRAY
  PODS -->|/metrics| PROM --> AMP

  CW --> AMG
  LOKI --> AMG
  XRAY --> AMG
  AMP --> AMG
  CWM --> AMG

  AMP --> AM --> SNS
  SNS --> PD
  SNS --> SLACK
```

## 5.2 — Pilier Logs

```mermaid
flowchart LR
  classDef app   fill:#c7d2fe,stroke:#4338ca,color:#000
  classDef agent fill:#fef9c3,stroke:#a16207,color:#000
  classDef store fill:#dcfce7,stroke:#15803d,color:#000

  PODS[Pods stdout<br/>JSON structured<br/>trace_id + correlation_id]:::app
  FB[Fluent Bit<br/>DaemonSet<br/>IRSA role]:::agent

  subgraph HOT["Hot tier (30j)"]
    CW[CloudWatch Logs<br/>/aws/eks/.../apps]:::store
  end
  subgraph WARM["Warm tier (90j)"]
    LOKI[Loki on EKS<br/>S3 chunks + indexes]:::store
  end
  subgraph COLD["Cold tier (7y)"]
    S3L[S3 log-archive<br/>Glacier Deep<br/>Object Lock]:::store
  end

  PODS --> FB
  FB --> CW
  FB --> LOKI
  CW -.Firehose.-> S3L
  LOKI -.lifecycle.-> S3L
```

## 5.3 — Pilier Métriques + SLO

```mermaid
flowchart LR
  classDef app   fill:#c7d2fe,stroke:#4338ca,color:#000
  classDef agent fill:#fef9c3,stroke:#a16207,color:#000
  classDef store fill:#dcfce7,stroke:#15803d,color:#000

  subgraph SRC["Sources de métriques"]
    direction TB
    APPM[App /metrics<br/>RED: Rate/Errors/Duration]:::app
    NODE[Node exporter<br/>USE: CPU/MEM/disk]:::app
    KSM[kube-state-metrics<br/>pods/deployments]:::app
    ISTIO[Istio telemetry<br/>request_duration]:::app
    CAD[cAdvisor<br/>container metrics]:::app
  end

  PROM[Prometheus agent<br/>remote_write]:::agent
  AMP[Amazon Managed<br/>Prometheus<br/>retention 150j]:::store

  SRC --> PROM --> AMP

  subgraph SLO["SLO recording rules (Google SRE burn rate)"]
    direction TB
    R1[slo:availability:rate5m]
    R2[slo:availability:rate1h]
    R3[slo:burn_rate:multi_window]
  end

  AMP --> SLO
```

**Dashboards clés** (Grafana) :
- **USE** par node : CPU/MEM/disk utilization/saturation/errors
- **RED** par service : Rate/Errors/Duration p50/p95/p99
- **Golden Signals Istio** : request_duration + success_rate + saturation
- **SLO dashboards** : burn rate multi-window + error budget remaining
- **Business KPIs** : signups/hour, checkout conversion, GMV

## 5.4 — Pilier Traces

```mermaid
flowchart LR
  classDef app   fill:#c7d2fe,stroke:#4338ca,color:#000
  classDef agent fill:#fef9c3,stroke:#a16207,color:#000
  classDef store fill:#dcfce7,stroke:#15803d,color:#000

  subgraph INSTR["Instrumentation"]
    direction TB
    AUTO[Auto-instrumentation<br/>Java agent / Node SDK / Go otel]:::app
    W3C[W3C Trace Context<br/>propagé via Istio headers]:::app
  end

  OTEL[OpenTelemetry Collector<br/>DaemonSet<br/>batch + sampling 10%]:::agent
  XRAY[AWS X-Ray<br/>service map]:::store
  TEMPO[Grafana Tempo<br/>optionnel pour full-fidelity]:::store

  INSTR --> OTEL
  OTEL --> XRAY
  OTEL -. optional .- TEMPO
```

- **Sampling** : head-based 10% + tail-based (erreurs + latence > p99) 100%
- **Corrélation** : `trace_id` injecté dans les logs → clic Grafana trace → logs
- **Service map** auto via X-Ray

## 5.5 — Alerting

```mermaid
flowchart LR
  classDef amp   fill:#dcfce7,stroke:#15803d,color:#000
  classDef route fill:#fef9c3,stroke:#a16207,color:#000
  classDef dest  fill:#fee2e2,stroke:#b91c1c,color:#000

  AMP[AMP Alertmanager<br/>recording rules SLO]:::amp
  ROUTE[Routing<br/>severity + team + tenant]:::route

  SNSCRIT[SNS prod-critical]:::route
  SNSWARN[SNS prod-warning]:::route

  PD[PagerDuty<br/>on-call rotation]:::dest
  SLACKP1[#alerts-p1]:::dest
  SLACKP3[#alerts-warnings]:::dest
  EMAIL[Email digest<br/>daily ops]:::dest

  AMP --> ROUTE
  ROUTE -->|P1/P2| SNSCRIT
  ROUTE -->|P3/P4| SNSWARN
  SNSCRIT --> PD
  SNSCRIT --> SLACKP1
  SNSWARN --> SLACKP3
  SNSWARN --> EMAIL
```

**Alertes SLO-based (burn rate) plutôt que seuils naïfs** :
- Page (P1) : burn rate × 14.4 sur 1h ET × 6 sur 5min → consommation 2% du budget en 1h
- Ticket (P3) : burn rate × 3 sur 6h ET × 1 sur 30min → tendance à surveiller

Chaque alerte a un **runbook** lié dans l'annotation `runbook_url`.

## 5.6 — Rétention par source

| Source | Hot | Warm | Cold | Coût-optim |
|---|---|---|---|---|
| Logs app | CW 30j | Loki S3 90j | S3 Glacier Deep 7y | lifecycle auto |
| Logs audit EKS/CloudTrail | CW 90j | — | S3 Object Lock 7y | compliance |
| Métriques Prom | AMP 150j | — | — | natif AMP |
| Traces | X-Ray 30j | — | — | sampling tail |
| VPC Flow Logs | CW 90j | S3 1y | Glacier Deep 7y | coût-critique |
