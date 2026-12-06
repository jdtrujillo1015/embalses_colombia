# Recursos que se crearon a mano en la consola y pasan a Terraform sin recrearse
# (la URL del dashboard no cambia).
import {
  to = aws_s3_bucket.datos
  id = "embalses-colombia"
}

import {
  to = aws_s3_bucket.dashboard
  id = "embalses-colombia-dashboard-025627370678"
}

import {
  to = aws_s3_bucket_server_side_encryption_configuration.datos
  id = "embalses-colombia"
}

import {
  to = aws_s3_bucket_server_side_encryption_configuration.dashboard
  id = "embalses-colombia-dashboard-025627370678"
}

import {
  to = aws_s3_bucket_public_access_block.dashboard
  id = "embalses-colombia-dashboard-025627370678"
}

import {
  to = aws_s3_bucket_policy.dashboard
  id = "embalses-colombia-dashboard-025627370678"
}

import {
  to = aws_cloudfront_distribution.dashboard
  id = "EBMGTJIQE9P78"
}

import {
  to = aws_cloudfront_origin_access_control.dashboard
  id = "E1DTOFUE7QBKFJ"
}
