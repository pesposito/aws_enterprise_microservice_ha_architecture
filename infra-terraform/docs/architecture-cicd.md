# 4️⃣ CI/CD — Build → Scan → Deploy (GitOps)

Pipeline GitOps : **GitHub Actions** pour le build/scan/push, **ArgoCD** pour le sync déclaratif, **Argo Rollouts** pour le canary piloté par métriques.

## 4.1 — Vue d'ensemble

```mermaid
flowchart LR
  classDef dev   fill:#fef9c3,stroke:#a16207,color:#000
  classDef ci    fill:#fde68a,stroke:#b45309,color:#000
  classDef reg   fill:#fce7f3,stroke:#be185d,color:#000
  classDef gitops fill:#dbeafe,stroke:#1d4ed8,color:#000
  classDef cd    fill:#ddd6fe,stroke:#6d28d9,color:#000
  classDef app   fill:#c7d2fe,stroke:#4338ca,color:#000
  classDef sec   fill:#fee2e2,stroke:#b91c1c,color:#000

  DEV([Developer]):::dev

  subgraph GH["① Source — GitHub"]
    APPREPO[App repo<br/>feature branch → PR → main]:::dev
    GITOPS[GitOps repo<br/>envs/prod/values.yaml]:::gitops
  end

  subgraph CI["② CI — GitHub Actions (ARC self-hosted runners)"]
    direction TB
    LINT[Lint + Unit tests]:::ci
    BUILD[Build image<br/>buildx multi-arch + cache S3]:::ci
    SCAN[Trivy + Semgrep + Snyk<br/>+ SBOM Syft]:::sec
    SIGN[Cosign keyless OIDC]:::sec
    PUSH[Push ECR]:::ci
    BUMP[Update GitOps<br/>bump image tag<br/>auto PR]:::ci
    LINT --> BUILD --> SCAN --> SIGN --> PUSH --> BUMP
  end

  subgraph REG["③ Registry"]
    ECR[(ECR repos<br/>+ Inspector scan<br/>+ Cosign signatures)]:::reg
  end

  subgraph CD["④ CD — ArgoCD + Argo Rollouts (sur EKS)"]
    direction TB
    ARGO[ArgoCD ApplicationSet<br/>sync PR merge]:::cd
    KYVERNO[Kyverno<br/>verifyImages Cosign]:::sec
    ROLL[Argo Rollouts<br/>canary 5% → 25% → 100%]:::cd
    ANAL[AnalysisTemplate<br/>Prometheus queries<br/>error rate p95 latency]:::cd
    PODS[Pods v1 + v2]:::app
    ARGO --> KYVERNO --> ROLL
    ROLL --> PODS
    ROLL -. promote/rollback .- ANAL
  end

  DEV -->|push PR| APPREPO
  APPREPO -->|trigger| CI
  PUSH --> ECR
  BUMP -->|PR| GITOPS
  GITOPS -->|webhook| ARGO
  ECR -.pull.-> PODS
```

## 4.2 — Pipeline détaillé par étape

| Étape | Outil | Gate | Fail-fast ? |
|---|---|---|---|
| Lint + tests unit | pytest / go test / vitest | coverage > 80% | ✅ |
| SAST | Semgrep + SonarQube | no `CRITICAL` | ✅ |
| SCA | Snyk OSS / Trivy fs | no `HIGH` CVE non-ignored | ✅ |
| Build image | docker buildx (cache S3) | — | ✅ |
| Image scan | Trivy + Inspector | no `CRITICAL` | ✅ |
| SBOM | Syft → S3 | tracé | ⚠️ warn |
| Sign | Cosign keyless (GitHub OIDC) | signature requise | ✅ |
| Push | ECR (IRSA role, OIDC fed) | tag immuable | ✅ |
| GitOps bump | PR auto `gitops-bot` | review humaine prod | ✅ |

## 4.3 — Environnements et promotion

```mermaid
flowchart LR
  classDef env fill:#dbeafe,stroke:#1d4ed8,color:#000
  classDef gate fill:#fee2e2,stroke:#b91c1c,color:#000

  PR[PR merge on main]:::env
  DEV[dev<br/>auto-deploy]:::env
  STG[staging<br/>auto-deploy<br/>+ E2E Playwright]:::env
  PROD[prod<br/>tag vX.Y.Z<br/>+ manual approval]:::env

  PR --> DEV
  DEV -->|green| STG
  STG -->|E2E OK| TAG[Git tag vX.Y.Z]:::gate
  TAG -->|approved reviewer| PROD
```

## 4.4 — Stratégies de déploiement par type de service

| Service | Stratégie | Justification |
|---|---|---|
| Stateless web/API | **Canary** via Argo Rollouts (5/25/50/100) | Rollback auto sur SLO breach |
| Services critiques (auth, payment) | **Blue/Green** | Switch atomique + smoke tests avant traffic shift |
| Workers asynchrones | **Rolling** | Pas d'impact client direct |
| Changements DB-breaking | **Blue/Green + expand/contract** | 2 phases : compat code → migration → cleanup |

## 4.5 — Sécurité supply chain

- **No static credentials** — GitHub OIDC federation → AWS IAM AssumeRole
- **Image provenance** — Cosign signature + SLSA attestations
- **Kyverno admission** — refuse pod sans signature valide
- **ECR immutable tags** — pas de re-tag a posteriori
- **Audit** — tous les `Applications.sync` ArgoCD → CloudTrail
