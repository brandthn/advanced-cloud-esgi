variable "project" {
  type    = string
  default = "telecom-churn"
}

variable "region" {
  type    = string
  default = "eu-west-1"
}

variable "bucket_name" {
  type    = string
  default = "telecom-churn-rate"
}

variable "notebook_instance_type" {
  type        = string
  default     = "ml.t3.medium"
  description = "Instance pour le développement et l'entraînement (ml.t3.medium suffit pour 230k lignes; passer à ml.m5.large si trop lent)"
}

variable "notebook_volume_size" {
  type        = number
  default     = 20
  description = "Taille du volume EBS en GB"
}

# Date de partition utilisée pour upload du dataset initial (EMR)
variable "initial_data_dt" {
  type    = string
  default = "2026-05-01"
}
