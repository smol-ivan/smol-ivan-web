locals {
  site_records = {
    root_a    = { name = local.domain, type = "A" }
    root_aaaa = { name = local.domain, type = "AAAA" }
    www_a     = { name = local.www, type = "A" }
    www_aaaa  = { name = local.www, type = "AAAA" }
  }
}

resource "aws_route53_record" "site" {
  for_each = local.site_records

  zone_id = data.aws_ssm_parameter.zone_id.value
  name    = each.value.name
  type    = each.value.type

  alias {
    name                   = aws_cloudfront_distribution.site.domain_name
    zone_id                = aws_cloudfront_distribution.site.hosted_zone_id
    evaluate_target_health = false
  }
}
