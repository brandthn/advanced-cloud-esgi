# =============================================================================
# Dashboard client — bucket statique + CloudFront avec 2 origins (OAC)
#
# Architecture :
#   CloudFront ──► dashboard bucket  (default behavior, sert index.html)
#              └─► data bucket       (paths /predictions/* et /gold/*)
#
# Les deux buckets restent privés ; CloudFront y accède via Origin Access Control.
# =============================================================================

# -----------------------------------------------------------------------------
# Bucket dashboard (héberge index.html + assets statiques)
# -----------------------------------------------------------------------------
resource "aws_s3_bucket" "dashboard" {
  bucket = "${var.bucket_name}-dashboard"

  tags = {
    Project = var.project
    Purpose = "client-dashboard-static-site"
  }
}

resource "aws_s3_bucket_public_access_block" "dashboard" {
  bucket                  = aws_s3_bucket.dashboard.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "dashboard" {
  bucket = aws_s3_bucket.dashboard.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# -----------------------------------------------------------------------------
# Upload du dashboard HTML
# -----------------------------------------------------------------------------
resource "aws_s3_object" "dashboard_index" {
  bucket       = aws_s3_bucket.dashboard.id
  key          = "index.html"
  source       = "${path.module}/../web/index.html"
  etag         = filemd5("${path.module}/../web/index.html")
  content_type = "text/html"
}

# -----------------------------------------------------------------------------
# Origin Access Control — un seul OAC partagé par les deux origins
# -----------------------------------------------------------------------------
resource "aws_cloudfront_origin_access_control" "main" {
  name                              = "${var.project}-oac"
  description                       = "OAC pour dashboard et data buckets"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# -----------------------------------------------------------------------------
# Distribution CloudFront
# -----------------------------------------------------------------------------
resource "aws_cloudfront_distribution" "dashboard" {
  enabled             = true
  is_ipv6_enabled     = true
  default_root_object = "index.html"
  comment             = "Telecom churn — client dashboard"
  price_class         = "PriceClass_100" # Edge locations EU + US (suffisant)

  # Origin 1 : bucket dashboard (HTML)
  origin {
    domain_name              = aws_s3_bucket.dashboard.bucket_regional_domain_name
    origin_id                = "dashboard-bucket"
    origin_access_control_id = aws_cloudfront_origin_access_control.main.id
  }

  # Origin 2 : bucket data (metrics.json + gold CSV)
  origin {
    domain_name              = aws_s3_bucket.data.bucket_regional_domain_name
    origin_id                = "data-bucket"
    origin_access_control_id = aws_cloudfront_origin_access_control.main.id
  }

  # Default behavior — sert le dashboard.
  # CachingDisabled : index.html est un fichier de bootstrap (~30 KB) qui peut changer
  # entre 2 visites client. On évite l'invalidation manuelle à chaque déploiement.
  # Les assets (Chart.js, PapaParse) sont chargés depuis CDN externe → pas d'impact perf.
  default_cache_behavior {
    target_origin_id       = "dashboard-bucket"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true

    cache_policy_id = "4135ea2d-6df8-44a3-9df3-4b5a84be39ad" # CachingDisabled
  }

  # Behavior pour /predictions/* — sert metrics.json (cache court : données fraîches)
  ordered_cache_behavior {
    path_pattern           = "/predictions/*"
    target_origin_id       = "data-bucket"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true

    # Politique managée "CachingDisabled" — metrics.json doit être toujours frais
    cache_policy_id = "4135ea2d-6df8-44a3-9df3-4b5a84be39ad"
  }

  # Behavior pour /gold/* — sert le CSV agrégé EMR (cache long : données stables)
  ordered_cache_behavior {
    path_pattern           = "/gold/*"
    target_origin_id       = "data-bucket"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true

    cache_policy_id = "658327ea-f89d-4fab-a63d-7e88639e58f6" # CachingOptimized
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }

  tags = {
    Project = var.project
    Purpose = "client-dashboard-cdn"
  }
}

# -----------------------------------------------------------------------------
# Bucket policy — dashboard bucket : autorise CloudFront via OAC
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "dashboard_bucket_policy" {
  statement {
    sid    = "AllowCloudFrontReadDashboard"
    effect = "Allow"

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.dashboard.arn}/*"]

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.dashboard.arn]
    }
  }
}

resource "aws_s3_bucket_policy" "dashboard" {
  bucket = aws_s3_bucket.dashboard.id
  policy = data.aws_iam_policy_document.dashboard_bucket_policy.json
}

# -----------------------------------------------------------------------------
# Bucket policy — data bucket : autorise CloudFront sur /predictions/* et /gold/*
# Scope volontairement restreint : silver/, models/, code/ restent inaccessibles.
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "data_bucket_policy" {
  statement {
    sid    = "AllowCloudFrontReadPredictionsAndGold"
    effect = "Allow"

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    actions = ["s3:GetObject"]
    resources = [
      "${aws_s3_bucket.data.arn}/predictions/*",
      "${aws_s3_bucket.data.arn}/gold/*",
    ]

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.dashboard.arn]
    }
  }
}

resource "aws_s3_bucket_policy" "data_for_cloudfront" {
  bucket = aws_s3_bucket.data.id
  policy = data.aws_iam_policy_document.data_bucket_policy.json
}
