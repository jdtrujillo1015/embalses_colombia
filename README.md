# Embalse El Peñol-Guatapé — Monitor de Volumen

> **English summary.** Daily forecasting of the usable volume of El Peñol-Guatapé, Colombia's largest hydropower reservoir. A scheduled AWS Lambda ingests data from the XM energy-market API into S3, a GitHub Actions job (OIDC, no stored keys) retrains four time-series models (Holt-Winters ETS, LSTM, ARMA-GARCH, ARIMA) and publishes 7/15/30-day forecasts to a dashboard on CloudFront. All infrastructure is defined in Terraform and runs for well under USD 1 a month. Best model in the latest retraining: LSTM, **0.73% MAPE** out of sample over a 30-day horizon.
>
> **Stack:** Python · statsmodels · pmdarima · arch · TensorFlow/Keras · Terraform · AWS Lambda · EventBridge Scheduler · S3 · CloudFront · CloudWatch · SNS · GitHub Actions (OIDC)

Sistema de predicción del volumen útil del embalse El Peñol-Guatapé (Colombia) con despliegue automático en AWS.

**Dashboard en vivo:** [https://d12u2i9a3oakm0.cloudfront.net](https://d12u2i9a3oakm0.cloudfront.net)

---

## Descripción

El embalse El Peñol-Guatapé es el principal activo de generación hidroeléctrica de Colombia, con una capacidad útil de ~1.100 Mm³. Su volumen determina el despacho de energía del Sistema Interconectado Nacional (SIN), el abastecimiento de agua del oriente antioqueño y la operación de compuertas de Empresas Públicas de Medellín (EPM).

Este proyecto construye un pipeline de MLOps, con toda la infraestructura en Terraform, que ingesta datos diarios de la API de XM (operador del mercado energético colombiano), entrena cuatro modelos de series de tiempo y publica pronósticos a 7, 15 y 30 días en un dashboard público actualizado automáticamente.

---

## Arquitectura

```
EventBridge Scheduler (10:00 a. m. hora Colombia)
      │
      ▼
Lambda embalses-ingesta ──► API XM (últimos 45 días, sin duplicados)
      │
      ▼
S3 data/raw/  (Parquet particionado por año/mes)
      │
GitHub Actions "Modelos diarios" (10:30 a. m., OIDC → rol IAM)
      │
      ├── Procesamiento ──► S3 data/curated/
      ├── ARIMA · ARMA-GARCH · Holt-Winters · LSTM
      │     entrenamiento ──► S3 models/<modelo>/
      │     inferencia ─────► S3 predictions/<modelo>/
      └── Dashboard ──► S3 privado ──► CloudFront (HTTPS)

CloudWatch: alarma si la ingesta falla ──► SNS (correo)
AWS Budgets: aviso al 80 % de 5 USD y si el pronóstico del mes los supera
```

La versión anterior corría en un SageMaker Pipeline de 11 pasos. Se migró a Lambda + GitHub Actions porque cuatro modelos pequeños que corren una vez al día no justifican instancias de SageMaker, y porque la ingesta dejaba fechas duplicadas que tumbaron el pipeline en julio de 2026: la Lambda nueva vuelve a bajar los últimos 45 días y los une con lo existente.
---

## Modelos

| Modelo | MAPE test | MAE test | RMSE test |
|--------|-----------|----------|-----------|
| LSTM (2 capas) | **0.73%** | **5.90 Mm³** | **7.46 Mm³** |
| ARMA-GARCH(1,1) | 1.82% | 8.68 Mm³ | 12.04 Mm³ |
| Holt-Winters ETS | 2.55% | 12.13 Mm³ | 17.86 Mm³ |
| ARIMA | 5.91% | 28.24 Mm³ | 29.91 Mm³ |

Reentrenamiento del 6 de diciembre de 2026: split cronológico 80/20 sobre 4.357 observaciones diarias (2015-01-01 a 2026-12-05). Métricas fuera de muestra sobre los primeros 30 días del conjunto de test (horizonte operativo). Los modelos se reentrenan cada día, así que las cifras cambian con los datos nuevos.

En la versión de junio de 2026 (datos hasta mayo), Holt-Winters fue el mejor modelo con 0.57% de MAPE. Al sumar seis meses de datos se corre el corte 80/20 y cambia el periodo de prueba; en el reentrenamiento actual el LSTM queda primero. Por eso el dashboard muestra los cuatro modelos y no uno solo.

---

## Stack tecnológico

| Capa | Tecnología |
|------|------------|
| Infraestructura como código | Terraform (estado en S3 con bloqueo nativo) |
| Ingesta | AWS Lambda (Python 3.12) + EventBridge Scheduler |
| Entrenamiento e inferencia | GitHub Actions, rol IAM por OIDC |
| Almacenamiento | Amazon S3 (cifrado, sin acceso público, versiones a 30 días) |
| Dashboard | HTML/JS estático en S3 privado + CloudFront (OAC) |
| Monitoreo | CloudWatch Alarms, SNS, AWS Budgets |
| Datos | API pública de XM |
| Modelos | pmdarima, arch, statsmodels, TensorFlow/Keras |
---

## Estructura del repositorio

```
embalses_colombia/
├── infra/                      # Terraform: S3, CloudFront, Lambda, IAM, alarmas, presupuesto
├── ingesta/handler.py          # Lambda: API XM → S3 raw
├── modelos/                    # Un script por paso
│   ├── procesamiento_guatape.py
│   ├── entrenamiento_{arima,garch,hw,lstm}.py
│   ├── inferencia_{arima,garch,hw,lstm}.py
│   └── dashboard.py
├── pipeline.py                 # Orquesta los pasos (antes: SageMaker Pipeline)
├── .github/workflows/modelos.yml
├── notebooks/                  # EDA y el orquestador original de SageMaker
└── requirements.txt
```
---

## Despliegue

### Requisitos
- Cuenta AWS y un perfil del CLI con permisos de administrador para el primer despliegue
- Terraform ≥ 1.10

### Pasos

```bash
# 1. Bucket para el estado de Terraform (una sola vez)
aws s3api create-bucket --bucket embalses-colombia-tfstate-<cuenta>
aws s3api put-bucket-versioning --bucket embalses-colombia-tfstate-<cuenta> \
    --versioning-configuration Status=Enabled

# 2. Infraestructura
cd infra
echo 'alert_email = "tu-correo@ejemplo.com"' > terraform.tfvars
terraform init
terraform plan -out plan.tfplan
terraform apply plan.tfplan

# 3. GitHub: variable con el rol que asume el workflow
gh variable set AWS_ROLE_ARN --body "$(terraform output -raw github_role_arn)"

# 4. Carga histórica (una vez) y prueba de punta a punta
aws lambda invoke --function-name embalses-ingesta \
    --payload '{"desde": "2015-01-01"}' --cli-binary-format raw-in-base64-out out.json
gh workflow run modelos.yml
```

Los buckets y la distribución de CloudFront se crearon originalmente en la consola y se incorporaron a Terraform con bloques `import` (`infra/imports.tf`), sin recrearlos.
---

## Fuente de datos

- **Operador:** XM S.A. E.S.P. — operador del Sistema Interconectado Nacional de Colombia
- **Variable:** `VoluUtilDiarMasa` — volumen útil diario del embalse (m³)
- **Embalse:** `PENOL` (El Peñol-Guatapé)
- **Cobertura:** 2015-01-01 hasta hoy (actualización diaria automática)
- **Acceso:** API pública gratuita (`https://servapibi.xm.com.co/daily`)

---

## Autor

Juan David Trujillo — [github.com/jdtrujillo1015](https://github.com/jdtrujillo1015)
