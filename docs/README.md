# Documentation

Technical documentation for [smol-ivan-web](../README.md). The main README gives the overview; these pages go one level deeper.

| Document                              | Covers                                                                                                            |
| ------------------------------------- | ----------------------------------------------------------------------------------------------------------------- |
| [Pipelines](pipelines.md)             | The CI and deploy workflows, repository variables, the deploy role's permissions and why there is no environment. |
| [Architecture Decision Records](adr/) | Why things are the way they are, and which alternatives were considered.                                          |

## Architecture Decision Records

| #                                                | Decision                                                  | Status             |
| ------------------------------------------------ | --------------------------------------------------------- | ------------------ |
| [0001](adr/0001-ec2-instead-of-s3-cloudfront.md) | Serve the static site from EC2 instead of S3 + CloudFront | Superseded by 0002 |
| [0002](adr/0002-s3-cloudfront-with-oidc.md)      | Serve the site from S3 + CloudFront, deployed with OIDC   | Accepted           |

The EC2-era ADRs (monitoring stack, certbot, image tags) and docs (infrastructure, runtime) live in the [`v1-ec2`](https://github.com/smol-ivan/smol-ivan-web/tree/v1-ec2) tag.
