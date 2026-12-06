# ── Datos: crudos, curados, modelos y predicciones ───────────────────────────
resource "aws_s3_bucket" "datos" {
  bucket = local.bucket_datos
}

resource "aws_s3_bucket_public_access_block" "datos" {
  bucket                  = aws_s3_bucket.datos.id
  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "datos" {
  bucket = aws_s3_bucket.datos.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Cada día se guarda una copia de modelos y predicciones en versions/<fecha>/.
# Sin esta regla el bucket crecía ~4 MB diarios (los modelos LSTM pesan).
resource "aws_s3_bucket_lifecycle_configuration" "datos" {
  bucket = aws_s3_bucket.datos.id

  dynamic "rule" {
    for_each = toset(flatten([
      for tipo in ["models", "predictions"] : [
        for m in ["arima", "garch", "hw", "lstm"] : "${tipo}/${m}/versions/"
      ]
    ]))
    content {
      id     = "expira-${replace(trimsuffix(rule.value, "/versions/"), "/", "-")}"
      status = "Enabled"
      filter {
        prefix = rule.value
      }
      expiration {
        days = var.dias_versiones
      }
    }
  }
}

# ── Dashboard: privado, solo CloudFront puede leerlo ─────────────────────────
resource "aws_s3_bucket" "dashboard" {
  bucket = local.bucket_dashboard
}

resource "aws_s3_bucket_public_access_block" "dashboard" {
  bucket                  = aws_s3_bucket.dashboard.id
  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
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

data "aws_iam_policy_document" "dashboard" {
  statement {
    sid       = "SoloCloudFront"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.dashboard.arn}/*"]
    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.dashboard.arn]
    }
  }
}

resource "aws_s3_bucket_policy" "dashboard" {
  bucket     = aws_s3_bucket.dashboard.id
  policy     = data.aws_iam_policy_document.dashboard.json
  depends_on = [aws_s3_bucket_public_access_block.dashboard]
}
