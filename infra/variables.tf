variable "region" {
  type    = string
  default = "us-east-1"
}

variable "alert_email" {
  description = "Correo que recibe las alertas de fallas y de presupuesto (va en terraform.tfvars, fuera del repo)"
  type        = string
}

variable "github_repo" {
  description = "Repositorio que puede asumir el rol de despliegue, como owner/nombre"
  type        = string
  default     = "jdtrujillo1015/embalses_colombia"
}

variable "github_ids" {
  description = "IDs numéricos de dueño y repositorio (formato de 'sub' con IDs inmutables de GitHub)"
  type        = object({ owner = string, repo = string })
  default     = { owner = "208080001", repo = "1263263151" }
}

variable "presupuesto_mensual_usd" {
  type    = number
  default = 5
}

variable "dias_versiones" {
  description = "Días que se guardan las versiones diarias de modelos y predicciones"
  type        = number
  default     = 30
}
