# 0002. Serve the site from S3 + CloudFront, deployed with OIDC

- **Status:** Accepted. Supersedes [0001](0001-ec2-instead-of-s3-cloudfront.md).
- **Date:** 2026-12

## Context

The site is 100 % static: an Astro build with no server-side logic. [ADR 0001](0001-ec2-instead-of-s3-cloudfront.md) put it on a single EC2 instance on purpose, to learn the layers that managed services hide. That goal was met: provisioning, Docker, nginx, TLS, SSH deploys and IAM were all done by hand.

Keeping the instance no longer pays for itself:

- It costs about **12 USD/month** to serve files that S3 and CloudFront serve for cents.
- It is a single point of failure, in one region, with no CDN.
- It needs ongoing work (OS updates, certificate renewal, disk and memory) and exposes SSH to the internet.
- Deploys relied on long-lived AWS keys and an SSH private key stored in GitHub secrets.

## Decision

- **Hosting:** a private **S3** bucket (all public access blocked) behind **CloudFront**, which reads it through **Origin Access Control (OAC)**. The bucket policy only allows this one distribution.
- **TLS:** a public **ACM** certificate in **us-east-1** (the only region CloudFront accepts), validated by DNS, covering the apex and `www`.
- **DNS:** **Route 53** alias records to the distribution. The hosted zone and the GitHub OIDC provider are **shared**: they live in the infra repo ([`smol-ivan-infra`](https://github.com/smol-ivan/smol-ivan-infra)) and this repo reads them through SSM parameters (`/shared/dns/zone_id`, `/shared/github/oidc_provider_arn`).
- **Routing:** a CloudFront Function redirects `www` to the apex (301) and maps clean URLs to `index.html`. Missing objects return `/404.html`.
- **Deploy:** GitHub Actions assumes an IAM role through **OIDC**. There are no stored AWS keys, no SSH and no containers. The role can only touch this bucket and this distribution.
- **State:** Terraform in `terraform/`, with remote state in the shared S3 bucket and native lockfile locking.

## Alternatives considered

| Option                                  | Why not                                                                                                                      |
| --------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------- |
| **Keep EC2 + Docker + nginx**           | Already learned from it. About 12 USD/month, a single host to patch, and SSH exposed.                                        |
| **Public S3 static website hosting**    | No HTTPS on a custom domain without CloudFront, and the bucket would have to be public. OAC keeps it private.                |
| **Origin Access Identity (OAI)**        | The legacy mechanism. OAC is the current one and supports SigV4 and SSE-KMS.                                                 |
| **Netlify / Vercel / GitHub Pages**     | Less to run, but also less AWS to learn and own, and this repo is a DevOps portfolio piece.                                  |
| **Static AWS keys in GitHub secrets**   | Long-lived credentials that can leak and must be rotated. OIDC issues short-lived credentials bound to this repo and branch. |
| **Zone and OIDC provider in this repo** | They are account-wide and used by other projects. Owning them here would couple unrelated stacks.                            |

## Consequences

**Positive**

- No servers: nothing to patch, no SSH, no certificate renewal (ACM renews on its own).
- A CDN with global edge caches, and HTTP/2 and HTTP/3.
- No long-lived secrets. The deploy role trusts only `refs/heads/main` of this repository.
- The whole stack is declared in Terraform and validated in CI.

**Negative**

- **Cost changes shape:** from about 12 USD/month to roughly **0.50-1 USD/month** (S3 storage and requests, CloudFront and DNS queries for a small site).
- The self-hosted monitoring stack (Uptime Kuma, Umami) had no place to run and was **retired** with the instance.
- Less hands-on contact with Linux hosts and reverse proxies. That learning is preserved in the [`v1-ec2`](https://github.com/smol-ivan/smol-ivan-web/tree/v1-ec2) tag.
- A dependency on the infra repo: if the SSM parameters it publishes change, this stack fails at plan time.
- The cache must be invalidated on every deploy, and the pipeline waits for it to finish.
