resource "aws_cloudfront_origin_access_control" "dashboard" {
  name                              = "oac-embalses-colombia-dashboard-025627370678.s3.us-e-mq5qbdznfwj"
  description                       = "Created by CloudFront"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

locals {
  origen_dashboard = "embalses-colombia-dashboard-025627370678.s3.us-east-1.amazonaws.com-mq5q9ablraq"
}

resource "aws_cloudfront_distribution" "dashboard" {
  enabled             = true
  is_ipv6_enabled     = true
  http_version        = "http2"
  default_root_object = "index.html"
  price_class         = "PriceClass_All"
  # Protección que CloudFront creó al montar la distribución (plan gratuito).
  web_acl_id = "arn:aws:wafv2:us-east-1:025627370678:global/webacl/CreatedByCloudFront-3de34a38/2bafac76-3aff-496b-ac54-b18be8b2e3cc"

  origin {
    origin_id                = local.origen_dashboard
    domain_name              = aws_s3_bucket.dashboard.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.dashboard.id
    connection_attempts      = 3
    connection_timeout       = 10
  }

  default_cache_behavior {
    target_origin_id       = local.origen_dashboard
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true
    # Política administrada "CachingOptimized"; el HTML trae Cache-Control de 15 min.
    cache_policy_id = "658327ea-f89d-4fab-a63d-7e88639e58f6"
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }
}

output "dashboard_url" {
  value = "https://${aws_cloudfront_distribution.dashboard.domain_name}"
}
