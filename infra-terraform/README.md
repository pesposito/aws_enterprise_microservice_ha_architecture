# AWS Microservice HA — Infrastructure Terraform

Infrastructure-as-code pour la plateforme microservices HA multi-AZ sur AWS (EKS).

## Arborescence

```
infra-terraform/
├── global/
│   └── bootstrap/            # S3 + DynamoDB pour remote state (apply manuel 1x)
├── modules/
│   ├── network/              # VPC, subnets, NAT, IGW, VPC endpoints
│   ├── security/             # KMS, IAM baseline, GuardDuty, Security Hub
│   ├── eks/                  # Cluster EKS + OIDC + addons managés
│   ├── eks-platform/         # Karpenter, ArgoCD, External Secrets, Istio, AWS LB Controller
│   ├── data-aurora/          # Aurora PostgreSQL cluster HA
│   ├── data-redis/           # ElastiCache Redis cluster mode
│   ├── data-s3/              # S3 buckets chiffrés + lifecycle + CRR
│   ├── edge/                 # Route53 + CloudFront + WAFv2 + ACM
│   ├── observability/        # AMP, AMG, CloudWatch log groups, OTel collector
│   └── cicd/                 # ECR, GitHub OIDC provider, ArgoCD bootstrap
└── envs/
    ├── prod/eu-west-3/       # Région primaire production
    ├── prod/eu-central-1/    # Région DR
    └── staging/eu-west-3/
```

## Prérequis

- Terraform `>= 1.9`
- AWS CLI configuré (SSO recommandé)
- `kubectl`, `helm`, `awscli` locaux
- Compte AWS déjà provisionné via Control Tower (voir `global/organizations` — non couvert ici)

## Bootstrap (une seule fois par compte/région)

```bash
cd global/bootstrap
terraform init
terraform apply
# Note les outputs : bucket_name, lock_table_name
```

Ensuite, chaque env référence ce backend dans `backend.tf`.

## Workflow standard

```bash
cd envs/prod/eu-west-3
terraform init
terraform plan -out plan.out
terraform apply plan.out
```

## Conventions

- **Naming** : `<project>-<env>-<region>-<resource>` (ex: `mshop-prod-euw3-vpc`)
- **Tagging** obligatoire via `default_tags` : `Project`, `Env`, `Owner`, `CostCenter`, `ManagedBy=terraform`
- **Versions** pinnées dans chaque `providers.tf`
- **Secrets** : jamais en clair ; SOPS + KMS ou SSM Parameter Store SecureString
- **State** : 1 state par `env × region × layer` (évite blast radius)

## CI

- `terraform fmt -check -recursive`
- `terraform validate` par module
- `tflint` + `tfsec` + `checkov` en pre-commit
- Atlantis ou Spacelift pour PR workflow avec plan review
