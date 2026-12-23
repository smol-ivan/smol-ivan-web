# smol-ivan-web

Personal website and portfolio ([smol-ivan.xyz](https://smol-ivan.xyz)), and my hands-on introduction to cloud infrastructure: **AWS (S3, CloudFront, ACM, Route 53, IAM)**, **Terraform** and **CI/CD with GitHub Actions**.

The site is a static [Astro](https://astro.build) build served from a private S3 bucket behind CloudFront. The deploy authenticates to AWS with OIDC, so there are no stored keys.

## Architecture

```mermaid
flowchart LR
    dev([Developer]) -->|push / PR| gh[GitHub]

    subgraph CI["GitHub Actions"]
        integ[Integration<br/>prettier · astro check · build<br/>terraform validate · actionlint]
        deploy[Deploy<br/>build · sync · invalidate]
    end

    gh -->|pull_request| integ
    gh -->|push to main| deploy
    deploy -.->|OIDC: short-lived credentials| role[IAM deploy role]

    subgraph AWS["AWS (Terraform)"]
        role
        s3[(S3 bucket<br/>private)]
        cf[CloudFront<br/>+ OAC]
        acm[ACM certificate<br/>us-east-1]
        r53[Route 53<br/>shared zone]
    end

    deploy -->|s3 sync| s3
    deploy -->|create-invalidation| cf
    cf -->|OAC, SigV4| s3
    acm -.->|TLS| cf
    r53 -->|alias A / AAAA| cf
    user([Visitor]) -->|HTTPS| r53
    user --> cf
```

| Layer       | What runs there                                                                                                                                            |
| ----------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Hosting** | Private S3 bucket (public access blocked, encrypted). CloudFront reads it through Origin Access Control; the bucket policy allows only that distribution.  |
| **Edge**    | CloudFront with HTTP/2 and HTTP/3. A CloudFront Function redirects `www` to the apex and maps clean URLs to `index.html`. Missing pages return `404.html`. |
| **TLS/DNS** | ACM certificate in us-east-1, validated by DNS. Route 53 alias records, using a hosted zone shared from the infra repo.                                    |
| **CI/CD**   | GitHub Actions. Validation on every PR, deploy on every push to `main`, authenticated with OIDC.                                                           |

Why it looks like this: [ADR 0002](docs/adr/0002-s3-cloudfront-with-oidc.md).

## Documentation

- [Pipelines](docs/pipelines.md): workflows, repository variables, deploy role permissions, and why the job has no `environment`.
- [Architecture Decision Records](docs/README.md#architecture-decision-records): why each major choice was made.

## Where each resource lives

| Resource                                                                  | Repo                                                              |
| ------------------------------------------------------------------------- | ----------------------------------------------------------------- |
| Site code, content, workflows                                             | this repo                                                         |
| S3 bucket, CloudFront, OAC, ACM certificate, DNS records, deploy IAM role | this repo, [`terraform/`](terraform/)                             |
| Route 53 hosted zone, GitHub OIDC provider, Terraform state bucket        | [`smol-ivan-infra`](https://github.com/smol-ivan/smol-ivan-infra) |

This repo reads the shared values from SSM parameters (`/shared/dns/zone_id`, `/shared/github/oidc_provider_arn`), so the two stacks stay decoupled.

## Repository layout

```
.
├── src/                  # Astro site (pages, layouts, content collections)
├── terraform/            # S3, CloudFront, ACM, Route 53 records, OIDC deploy role
├── docs/                 # Pipelines doc and ADRs
├── .github/workflows/    # integration.yml, deploy.yml, pr-agent.yml
└── flake.nix             # Reproducible dev shell (Nix)
```

## Running locally

The dev shell provides Node.js 24, pnpm, Terraform, TFLint, AWS CLI and actionlint.

```sh
nix develop        # or `direnv allow` once (the repo ships an .envrc)
pnpm install
pnpm dev           # http://localhost:4321
```

Without Nix, install Node.js >= 24 and pnpm and run the same commands.

## Building

```sh
pnpm build         # static output in dist/
pnpm preview       # serve dist/ locally
pnpm check         # astro check
pnpm exec prettier --check .
```

## CI/CD

| Workflow                                               | Trigger                | What it does                                                                                                                                 |
| ------------------------------------------------------ | ---------------------- | -------------------------------------------------------------------------------------------------------------------------------------------- |
| [`integration.yml`](.github/workflows/integration.yml) | Pull request to `main` | Prettier, `astro check`, build, `actionlint`. If `terraform/**` changed: `fmt`, `validate` and TFLint.                                       |
| [`deploy.yml`](.github/workflows/deploy.yml)           | Push to `main`, manual | Builds, assumes the deploy role via OIDC, syncs to S3 (hashed assets cached for a year, HTML revalidated), invalidates CloudFront and waits. |
| [`pr-agent.yml`](.github/workflows/pr-agent.yml)       | Pull request           | Generates PR descriptions with an LLM.                                                                                                       |

Details in [docs/pipelines.md](docs/pipelines.md).

## Manual deploy

With AWS credentials for the account (values from `terraform output` in `terraform/`):

```sh
nix develop
pnpm install --frozen-lockfile && pnpm build

aws s3 sync dist/_astro/ "s3://$S3_BUCKET/_astro/" --delete \
  --cache-control "public,max-age=31536000,immutable"
aws s3 sync dist/ "s3://$S3_BUCKET/" --delete --exclude "_astro/*" \
  --cache-control "public,max-age=0,must-revalidate"
aws cloudfront create-invalidation --distribution-id "$DISTRIBUTION_ID" --paths "/*"
```

The workflow can also be run from the Actions tab (`workflow_dispatch`).

To provision or change the infrastructure:

```sh
cd terraform
cp backend.hcl.example backend.hcl   # set the shared state bucket
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
```

## Previous version

Until 2026-12 the site ran on a single EC2 `t3.micro` with Docker Compose: nginx served the static build, a certbot sidecar handled Let's Encrypt, images went through ECR and were deployed over SSH, and Uptime Kuma and Umami were self-hosted next to it. It cost about 12 USD/month. That state is frozen in the [`v1-ec2`](https://github.com/smol-ivan/smol-ivan-web/tree/v1-ec2) tag, and the reasons for moving are in [ADR 0001](docs/adr/0001-ec2-instead-of-s3-cloudfront.md) and [ADR 0002](docs/adr/0002-s3-cloudfront-with-oidc.md).

## Known limitations and roadmap

- [ ] Pin third-party actions to commit SHAs.
- [ ] `sitemap.xml` and `robots.txt`.
- [ ] Bring smol-tube under IaC, using the shared hosted zone.
- [ ] Uptime monitoring and analytics for the new stack (pending, low priority for now).
