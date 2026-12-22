resource "aws_cloudfront_origin_access_control" "site" {
  name                              = "${local.project}-oac"
  description                       = "OAC for the ${local.project} S3 origin"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

data "aws_cloudfront_cache_policy" "caching_optimized" {
  name = "Managed-CachingOptimized"
}

resource "aws_cloudfront_function" "router" {
  name    = "${local.project}-router"
  runtime = "cloudfront-js-2.0"
  comment = "www -> apex 301 and clean URLs -> index.html"
  publish = true
  code    = <<-EOT
    function handler(event) {
      var request = event.request;
      var host = request.headers.host ? request.headers.host.value : "";
      var uri = request.uri;

      if (host === "${local.www}") {
        var qs = Object.keys(request.querystring).map(function (k) {
          var q = request.querystring[k];
          if (q.multiValue) {
            return q.multiValue.map(function (m) { return k + "=" + m.value; }).join("&");
          }
          return q.value === "" ? k : k + "=" + q.value;
        }).join("&");

        return {
          statusCode: 301,
          statusDescription: "Moved Permanently",
          headers: {
            location: { value: "https://${local.domain}" + uri + (qs ? "?" + qs : "") }
          }
        };
      }

      if (uri.endsWith("/")) {
        request.uri = uri + "index.html";
      } else if (uri.split("/").pop().indexOf(".") === -1) {
        request.uri = uri + "/index.html";
      }

      return request;
    }
  EOT
}

resource "aws_cloudfront_distribution" "site" {
  enabled             = true
  is_ipv6_enabled     = true
  http_version        = "http2and3"
  default_root_object = "index.html"
  price_class         = "PriceClass_100"
  aliases             = [local.domain, local.www]
  comment             = local.project

  origin {
    origin_id                = "s3-site"
    domain_name              = aws_s3_bucket.site.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.site.id
  }

  default_cache_behavior {
    target_origin_id       = "s3-site"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true
    cache_policy_id        = data.aws_cloudfront_cache_policy.caching_optimized.id

    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.router.arn
    }
  }

  custom_error_response {
    error_code         = 403
    response_code      = 404
    response_page_path = "/404.html"
  }

  custom_error_response {
    error_code         = 404
    response_code      = 404
    response_page_path = "/404.html"
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    acm_certificate_arn      = aws_acm_certificate_validation.site.certificate_arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }
}
