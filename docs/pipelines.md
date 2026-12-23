# Pipelines

All automation lives in [`.github/workflows/`](../.github/workflows/). The model is trunk-based: work happens on a branch, a pull request to `main` is validated, and merging to `main` deploys.

```mermaid
flowchart LR
    branch[Feature branch] -->|open PR| ci{Integration}
    ci -->|fails| fix[Fix and push again]
    fix --> ci
    ci -->|passes| merge[Merge to main]
    merge --> deploy[Deploy]
    deploy --> s3[(S3)] --> cf[CloudFront]
```

## Integration (`integration.yml`)

**Trigger:** pull request to `main` (`opened`, `reopened`, `ready_for_review`, `synchronize`). Permissions: `contents: read`. The jobs are independent and run in parallel.

| Job          | What it does                                                                                                                                      |
| ------------ | ------------------------------------------------------------------------------------------------------------------------------------------------- |
| `build`      | `pnpm install --frozen-lockfile`, `prettier --check .`, `astro check`, `pnpm build`, and checks that `dist/index.html` and `dist/404.html` exist. |
| `changes`    | Detects whether the PR touches `terraform/**` (`dorny/paths-filter`).                                                                             |
| `terraform`  | Only if `terraform/**` changed: `fmt -check`, `init -backend=false`, `validate`, and `tflint`. It is skipped, not failed, otherwise.              |
| `actionlint` | Lints the workflow files.                                                                                                                         |

`--frozen-lockfile` fails if `pnpm-lock.yaml` is out of sync with `package.json`, so CI never resolves different versions than the committed ones. `terraform init -backend=false` means CI validates the code without touching the remote state or needing AWS credentials.

`pr-agent.yml` also runs on pull requests and generates the PR description with an LLM. It is unrelated to deploys.

## Deploy (`deploy.yml`)

**Trigger:** push to `main`, or manual (`workflow_dispatch`). Pushes that only change `terraform/**` or `**.md` are ignored, since they do not alter the site.

**Concurrency:** group `deploy` with `cancel-in-progress: false`. Two quick merges queue instead of overlapping, and a running deploy is never cut in half.

```mermaid
sequenceDiagram
    participant GA as GitHub Actions
    participant STS as AWS STS
    participant S3 as S3 bucket
    participant CF as CloudFront

    GA->>GA: pnpm build, verify dist/
    GA->>STS: AssumeRoleWithWebIdentity (OIDC token)
    STS-->>GA: short-lived credentials
    GA->>S3: sync dist/_astro (immutable, 1 year)
    GA->>S3: sync the rest (max-age=0, must-revalidate)
    GA->>CF: create-invalidation /*
    GA->>CF: wait invalidation-completed
```

- **Two syncs, two cache policies.** Astro fingerprints everything in `_astro/`, so those files are cached for a year (`immutable`). HTML and the rest must revalidate. The second sync uses `--exclude "_astro/*"` so its `--delete` does not remove the assets just uploaded.
- **`--delete`** removes objects that no longer exist in the build.
- **Invalidation and wait.** `/*` is invalidated and the job waits for it, so a green deploy means visitors already get the new version. The wait needs `cloudfront:GetInvalidation`.

## Repository variables

Set under Settings → Secrets and variables → Actions → **Variables**. They are not secrets (they are identifiers, not credentials), and there are no repository secrets: authentication is OIDC. Values come from the Terraform outputs.

| Variable                     | Terraform output  | Used for                               |
| ---------------------------- | ----------------- | -------------------------------------- |
| `AWS_DEPLOY_ROLE_ARN`        | `deploy_role_arn` | Role the workflow assumes.             |
| `AWS_REGION`                 | n/a (`us-west-2`) | Region for the AWS CLI and the bucket. |
| `S3_BUCKET`                  | `bucket_name`     | Sync target.                           |
| `CLOUDFRONT_DISTRIBUTION_ID` | `distribution_id` | Invalidation target.                   |

## Deploy role

Defined in [`terraform/oidc.tf`](../terraform/oidc.tf).

**Trust policy:** `sts:AssumeRoleWithWebIdentity` from the shared GitHub OIDC provider, with `aud = sts.amazonaws.com` and `sub = repo:smol-ivan/smol-ivan-web:ref:refs/heads/main`. Only workflows running on `main` of this repo can assume it. PRs and forks cannot.

**Permissions (least privilege):**

| Statement      | Actions                                                       | Resource              |
| -------------- | ------------------------------------------------------------- | --------------------- |
| `ListBucket`   | `s3:ListBucket`                                               | the site bucket       |
| `WriteObjects` | `s3:PutObject`, `s3:DeleteObject`                             | objects in the bucket |
| `Invalidate`   | `cloudfront:CreateInvalidation`, `cloudfront:GetInvalidation` | the site distribution |

No `s3:GetObject` is needed: `sync` lists the bucket and compares. Reads by visitors go through CloudFront's OAC, not this role.

## Why the job does not use `environment`

When a job declares `environment: X`, GitHub changes the OIDC `sub` claim to `repo:<owner>/<repo>:environment:X`. The trust policy above matches `ref:refs/heads/main`, so adding an environment would make `AssumeRoleWithWebIdentity` fail unless the trust policy were changed too. For a single-environment personal site, branch-based trust is simpler and just as strict: the deploy is already limited to pushes on `main`. If a protected environment (manual approval) is ever wanted, change the `sub` condition to `environment:production` in the same PR.

## Manual deploy

The workflow can be run from the Actions tab (`workflow_dispatch`). To deploy from a laptop, with AWS credentials for the account:

```sh
nix develop
pnpm install --frozen-lockfile && pnpm build

aws s3 sync dist/_astro/ "s3://$S3_BUCKET/_astro/" --delete \
  --cache-control "public,max-age=31536000,immutable"
aws s3 sync dist/ "s3://$S3_BUCKET/" --delete --exclude "_astro/*" \
  --cache-control "public,max-age=0,must-revalidate"
aws cloudfront create-invalidation --distribution-id "$DISTRIBUTION_ID" --paths "/*"
```

Read the values from `terraform output` in `terraform/`. Your own user needs permissions equivalent to the deploy role.

## Rolling back

There is no automatic rollback. Revert the bad commit on `main` (or `git revert`) and the normal deploy publishes the previous content. The queue means it runs right after any deploy in progress.
