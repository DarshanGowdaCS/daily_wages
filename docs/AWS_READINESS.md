# AWS Deployment Readiness (2026-12-24)

Nothing is deployed and no AWS account or infrastructure exists in this repository (no Terraform, CDK, CloudFormation, buildspec or workflows). This is a plan, not a record of work done. Prices and service limits change; confirm on the AWS pricing pages before committing.

## What is deployable today

| Component | Artifact | Ready? |
|---|---|---|
| API | `server/Dockerfile` (node:22-alpine, non-root `node` user) | Image builds and runs locally. Not production-ready until real mobile auth and a persistent mobile data model exist (blockers B1, B2); in production all mobile routes return 401. |
| Admin web | `admin-web/Dockerfile` (build, then nginx:1.27-alpine) | Image builds and runs. nginx runs as root; no CSP/HSTS. |
| Database | MongoDB 7 (replica set); PostgreSQL 17 kept only as legacy migration source | Local containers only. See `MONGODB_MIGRATION.md`. |

## Recommended services (based on the actual stack)

| Need | AWS service | Reason |
|---|---|---|
| API container | ECS on Fargate behind an Application Load Balancer (or App Runner for the simplest path) | Existing Docker image; stateless once state is in MongoDB and object storage |
| Container images | ECR | |
| Database | Managed MongoDB-compatible service or Atlas, replica set, automated backups, encryption at rest, `tls=true` | Not verified: the app was only tested against MongoDB 7 in Docker. Image storage needs an S3 driver (only disk exists). |
| Admin web | S3 + CloudFront (static build of `admin-web`) with CloudFront proxying `/api/*` to the ALB, or the nginx container on Fargate | Same-origin `/api` keeps cookies and CSRF working; no CORS needed |
| TLS and DNS | ACM certificates, Route 53 | `__Host-` cookies require HTTPS |
| Secrets | Secrets Manager (`DATABASE_URL`, `ADMIN_ENCRYPTION_KEY`, `PAYMENT_WEBHOOK_SECRET`) | Injected as task environment secrets |
| Edge protection | AWS WAF on the ALB/CloudFront with rate-based rules | Complements in-app throttles |
| Logs and alarms | CloudWatch Logs, alarms on 5xx, DB CPU and storage | |
| OTP SMS | A provider choice is open: AWS End User Messaging (SMS) or an Indian SMS aggregator. India requires DLT registration of sender ID and templates. | Blocks mobile login |
| Profile photos (future) | S3 with private bucket, presigned uploads, virus/size checks | No upload API exists yet |
| CI/CD | GitHub Actions to ECR/ECS using OIDC role (no long-lived keys) | No CI exists |

Region: choose an India region (for example Mumbai) for latency and data-residency preferences; confirm availability of each service there.

## Readiness checklist

| Item | Status |
|---|---|
| HTTPS-ready config (`NODE_ENV=production` forces secure cookies, `ADMIN_ORIGIN` required) | Done in code, untested behind real TLS |
| `HOST`, `PORT`, `DATABASE_URL`, `DATABASE_POOL_SIZE`, `ADMIN_ORIGIN`, `ADMIN_ENCRYPTION_KEY`, `PAYMENT_WEBHOOK_SECRET` as environment config | Done (`server/.env.example`) |
| Dev tokens disabled in production | Done (`allowDevTokens`) |
| Health endpoints and container healthchecks | Missing |
| Graceful shutdown (SIGTERM closes the HTTP server and DB pool) | Not verified |
| Trusted-proxy handling for client IP | Missing (finding S7) |
| Migrations run safely with more than one instance | Missing lock (finding D2) |
| Database backups and restore drill | Not defined |
| Mobile auth, persistent mobile data, payments | Missing (B1 to B3) |
| IaC (Terraform or CDK) | Missing |
| CI pipeline: analyze, test, build images, scan | Missing |
| Monitoring and alerting | Missing |
| Cost estimate | Not produced; depends on traffic and Multi-AZ choices |

## Manual actions for the account owner

1. Create the AWS account through the official sign-up and enable MFA on the root user (see `DEVELOPER_ACCOUNT_CHECKLIST.md`).
2. Create an administrative IAM Identity Center user; do not use the root user for work.
3. Set a billing budget and alarm.
4. Decide the SMS provider and begin DLT registration if an Indian SMS route is chosen.
