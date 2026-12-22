locals {
  project = "smol-ivan-web"
  domain  = "smol-ivan.xyz"
  www     = "www.smol-ivan.xyz"

  default_tags = {
    project      = local.project
    "managed-by" = "terraform"
  }
}

provider "aws" {
  region = "us-west-2"

  default_tags {
    tags = local.default_tags
  }
}

# CloudFront only accepts ACM certificates from us-east-1.
provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"

  default_tags {
    tags = local.default_tags
  }
}

data "aws_caller_identity" "current" {}

# Shared resources owned by the infra repo.
data "aws_ssm_parameter" "zone_id" {
  name = "/shared/dns/zone_id"
}

data "aws_ssm_parameter" "github_oidc_provider_arn" {
  name = "/shared/github/oidc_provider_arn"
}
