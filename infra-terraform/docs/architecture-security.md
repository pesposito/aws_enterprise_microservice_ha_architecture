# 6️⃣ Security — KMS, IAM, GuardDuty, WAF, Secrets *(bonus)*

Sécurité by design, Zero Trust, least privilege. Organisation multi-comptes AWS (Control Tower), chiffrement partout, aucun accès humain direct aux instances.

## 6.1 — Vue d'ensemble par pilier

```mermaid
flowchart TB
  classDef edge  fill:#ffe8cc,stroke:#d97706,color:#000
  classDef iam   fill:#dbeafe,stroke:#1d4ed8,color:#000
  classDef net   fill:#fde68a,stroke:#b45309,color:#000
  classDef crypt fill:#fce7f3,stroke:#be185d,color:#000
  classDef det   fill:#fee2e2,stroke:#b91c1c,color:#000
  classDef sup   fill:#dcfce7,stroke:#15803d,color:#000

  subgraph PERIM["① Perimeter (Edge)"]
    WAF[AWS WAF v2<br/>OWASP + Bot Control + Rate]:::edge
    SHIELD[Shield Advanced<br/>DDoS L3/4/7 + DRT]:::edge
    CF[CloudFront<br/>TLS 1.2+ only]:::edge
  end

  subgraph IDENTITY["② Identity & Access"]
    SSO[IAM Identity Center<br/>SAML Okta/AzureAD<br/>Permission sets]:::iam
    IRSA[IRSA per workload<br/>OIDC federation]:::iam
    PB[Permissions Boundaries<br/>sur rôles devs]:::iam
    SCP[SCPs org-level<br/>deny régions / root / disable logs]:::iam
  end

  subgraph NETSEC["③ Network security"]
    SG[Security Groups<br/>SG-to-SG refs only<br/>deny-all default]:::net
    NACL[NACLs anti-spoof]:::net
    NP[K8s NetworkPolicies<br/>Cilium deny-all]:::net
    ISTIO[Istio AuthorizationPolicy<br/>L7 mTLS + JWT]:::net
  end

  subgraph CRYPTO["④ Cryptography"]
    KMS[KMS CMK per domain<br/>eks/rds/s3/secrets/logs/ebs<br/>rotation annuelle + MRK]:::crypt
    SM[Secrets Manager<br/>rotation Lambda 90j]:::crypt
    ACM[ACM TLS certs<br/>auto-renew]:::crypt
    TLS[TLS 1.2+ partout<br/>mTLS inter-pods]:::crypt
  end

  subgraph DETECT["⑤ Detection & Compliance"]
    GD[GuardDuty<br/>EKS runtime + S3 + malware<br/>+ RDS login events]:::det
    SH[Security Hub<br/>AFSBP + CIS 1.4]:::det
    CONF[AWS Config<br/>drift detection]:::det
    TRAIL[CloudTrail org-wide<br/>→ log-archive account]:::det
    INSPECT[Inspector v2<br/>ECR + EC2 CVE]:::det
    MACIE[Macie<br/>PII S3 detection]:::det
    FALCO[Falco K8s runtime<br/>suspicious syscalls]:::det
  end

  subgraph SUPPLY["⑥ Supply chain"]
    COSIGN[Cosign signatures]:::sup
    KYV[Kyverno verifyImages]:::sup
    SBOM[Syft SBOM → S3]:::sup
    ECRSCAN[ECR scan on push]:::sup
  end
```

## 6.2 — Organisation multi-comptes (AWS Organizations)

```mermaid
flowchart TB
  classDef ou  fill:#dbeafe,stroke:#1d4ed8,color:#000
  classDef acc fill:#fef9c3,stroke:#a16207,color:#000

  MGMT[Management account<br/>Organizations + SSO]:::acc

  subgraph OU_SEC["OU: Security"]
    SECAUDIT[security<br/>GuardDuty master<br/>Security Hub master]:::acc
    LOGARC[log-archive<br/>CloudTrail S3 vault<br/>Object Lock]:::acc
  end

  subgraph OU_WORK["OU: Workloads"]
    PROD[prod<br/>prod EKS + data]:::acc
    STG[staging]:::acc
    DEV[dev]:::acc
  end

  subgraph OU_SS["OU: Shared Services"]
    SHARED[shared-services<br/>ArgoCD / GitHub runners<br/>ECR]:::acc
  end

  subgraph OU_SBX["OU: Sandbox"]
    SBX[sandbox<br/>time-boxed]:::acc
  end

  MGMT --> OU_SEC
  MGMT --> OU_WORK
  MGMT --> OU_SS
  MGMT --> OU_SBX
```

**SCPs appliquées au niveau OU** :
- `deny` régions hors EU (`aws:RequestedRegion` ≠ eu-*)
- `deny` désactivation CloudTrail / Config / GuardDuty
- `deny` root user actions (sauf break-glass)
- `deny` création de KMS keys sans rotation
- `deny` modification des rôles IAM critiques

## 6.3 — Chiffrement (CMK par domaine)

```mermaid
flowchart LR
  classDef crypt fill:#fce7f3,stroke:#be185d,color:#000
  classDef cons  fill:#c7d2fe,stroke:#4338ca,color:#000

  subgraph KEYS["KMS CMK (1 per domain, rotation annuelle)"]
    direction TB
    K_EKS[CMK eks<br/>envelope encryption secrets]:::crypt
    K_RDS[CMK rds<br/>+ multi-region]:::crypt
    K_S3[CMK s3]:::crypt
    K_SEC[CMK secrets<br/>+ multi-region]:::crypt
    K_LOG[CMK logs]:::crypt
    K_EBS[CMK ebs]:::crypt
  end

  EKS[EKS secrets<br/>K8s etcd]:::cons
  RDS[Aurora + Redis<br/>at-rest]:::cons
  S3B[S3 buckets]:::cons
  SM[Secrets Manager]:::cons
  CW[CloudWatch Logs]:::cons
  EBS[EBS volumes + snapshots]:::cons

  K_EKS --> EKS
  K_RDS --> RDS
  K_S3 --> S3B
  K_SEC --> SM
  K_LOG --> CW
  K_EBS --> EBS
```

## 6.4 — Accès humain (zéro bastion EC2)

```mermaid
flowchart LR
  classDef user fill:#fef9c3,stroke:#a16207,color:#000
  classDef sso  fill:#dbeafe,stroke:#1d4ed8,color:#000
  classDef svc  fill:#dcfce7,stroke:#15803d,color:#000

  USER([Engineer]):::user
  OKTA[Okta IdP<br/>MFA + hardware key]:::sso
  SSO[IAM Identity Center<br/>permission set]:::sso

  USER -->|SAML| OKTA --> SSO

  SSO --> SSM[SSM Session Manager<br/>→ EC2/EKS nodes<br/>no SSH port open]:::svc
  SSO --> EKS[EKS API<br/>access entries<br/>SG CIDR corp]:::svc
  SSO --> RDS[RDS via SSM port-forward<br/>IAM DB auth]:::svc
  SSO --> CONSOLE[AWS Console<br/>role assume]:::svc

  SSM -.logs.-> S3L[S3 session logs<br/>Object Lock]
  EKS -.audit.-> CW[CloudWatch audit]
```

- **Aucun bastion EC2** à patcher
- **Aucune clé SSH statique**
- **Session Manager logs** → S3 + KMS (auditabilité complète)
- **Break-glass** : rôle spécial `EmergencyAdmin` avec alerte SNS immédiate à chaque assume

## 6.5 — Defense in depth (couches)

| Couche | Contrôle | Blocage |
|---|---|---|
| L1 Edge | Shield + WAF | DDoS, bots, OWASP Top 10 |
| L2 Network | SG + NACL + private subnets | Lateral movement |
| L3 K8s network | NetworkPolicies (Cilium) | Cross-namespace comms non-autorisées |
| L4 Service mesh | Istio AuthorizationPolicy + mTLS | Spoofing, eavesdropping inter-pods |
| L5 Workload | Pod Security Standards (restricted) | runAsRoot, privileged, hostPath |
| L6 Supply chain | Cosign + Kyverno + ECR scan | Images non-signées, CVE critiques |
| L7 Data | KMS encryption at-rest + TLS | Exfiltration disque, MITM |
| L8 Identity | SSO + MFA + permission boundaries | Privilege escalation |
| L9 Detection | GuardDuty + Falco + CloudTrail | Compromission post-breach |
