# ── Lambda de ingesta diaria (API XM → S3) ───────────────────────────────────
# Un solo archivo sin dependencias propias: pyarrow viene de la capa AWS SDK for pandas.
data "archive_file" "ingesta" {
  type        = "zip"
  source_file = "${path.module}/../ingesta/handler.py"
  output_path = "${path.module}/.build/ingesta.zip"
}

resource "aws_iam_role" "ingesta" {
  name = "embalses-ingesta-lambda"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "ingesta" {
  name = "s3-y-logs"
  role = aws_iam_role.ingesta.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject"]
        Resource = "${aws_s3_bucket.datos.arn}/data/raw/*"
      },
      {
        # Sin ListBucket, S3 responde AccessDenied en vez de NoSuchKey en meses nuevos.
        Effect    = "Allow"
        Action    = "s3:ListBucket"
        Resource  = aws_s3_bucket.datos.arn
        Condition = { StringLike = { "s3:prefix" = ["data/raw/*"] } }
      },
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.ingesta.arn}:*"
      }
    ]
  })
}

resource "aws_cloudwatch_log_group" "ingesta" {
  name              = "/aws/lambda/embalses-ingesta"
  retention_in_days = 30
}

resource "aws_lambda_function" "ingesta" {
  function_name    = "embalses-ingesta"
  role             = aws_iam_role.ingesta.arn
  runtime          = "python3.12"
  handler          = "handler.handler"
  filename         = data.archive_file.ingesta.output_path
  source_code_hash = data.archive_file.ingesta.output_base64sha256
  timeout          = 300
  memory_size      = 512
  layers           = ["arn:aws:lambda:${var.region}:336392948345:layer:AWSSDKPandas-Python312:29"]

  environment {
    variables = {
      BUCKET      = aws_s3_bucket.datos.id
      DIAS_REPASO = "45"
    }
  }

  depends_on = [aws_cloudwatch_log_group.ingesta]
}

# ── Programación diaria: 10:00 a. m. hora Colombia ───────────────────────────
resource "aws_iam_role" "programador" {
  name = "embalses-scheduler"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "scheduler.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = { StringEquals = { "aws:SourceAccount" = local.cuenta } }
    }]
  })
}

resource "aws_iam_role_policy" "programador" {
  name = "invocar-ingesta"
  role = aws_iam_role.programador.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "lambda:InvokeFunction"
      Resource = aws_lambda_function.ingesta.arn
    }]
  })
}

resource "aws_scheduler_schedule" "ingesta" {
  name                         = "embalses-ingesta-diaria"
  schedule_expression          = "cron(0 10 * * ? *)"
  schedule_expression_timezone = "America/Bogota"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = aws_lambda_function.ingesta.arn
    role_arn = aws_iam_role.programador.arn
    retry_policy {
      maximum_retry_attempts = 2
    }
  }
}
