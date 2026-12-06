# ── Rol que asume GitHub Actions por OIDC (sin llaves guardadas) ─────────────
# El proveedor OIDC de GitHub ya existe en la cuenta (lo comparte otro proyecto),
# así que solo se lee.
data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

resource "aws_iam_role" "github" {
  name = "embalses-github-actions"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = data.aws_iam_openid_connect_provider.github.arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = { "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com" }
        # Solo la rama main del repositorio (formato clásico y con IDs inmutables).
        StringLike = {
          "token.actions.githubusercontent.com:sub" = [
            "repo:${var.github_repo}:ref:refs/heads/main",
            "repo:${split("/", var.github_repo)[0]}@${var.github_ids.owner}/${split("/", var.github_repo)[1]}@${var.github_ids.repo}:ref:refs/heads/main",
          ]
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "github" {
  name = "pipeline-modelos"
  role = aws_iam_role.github.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "LeerCrudosEscribirCuradosModelosPredicciones"
        Effect = "Allow"
        Action = ["s3:GetObject", "s3:PutObject"]
        Resource = [
          "${aws_s3_bucket.datos.arn}/data/*",
          "${aws_s3_bucket.datos.arn}/models/*",
          "${aws_s3_bucket.datos.arn}/predictions/*",
        ]
      },
      {
        Sid      = "Listar"
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = aws_s3_bucket.datos.arn
      },
      {
        Sid      = "PublicarDashboard"
        Effect   = "Allow"
        Action   = "s3:PutObject"
        Resource = "${aws_s3_bucket.dashboard.arn}/index.html"
      }
    ]
  })
}

output "github_role_arn" {
  value = aws_iam_role.github.arn
}
