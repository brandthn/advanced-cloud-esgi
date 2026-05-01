resource "aws_s3_bucket" "data" {
  bucket = var.bucket_name

  tags = {
    Project = var.project
    Purpose = "ml-data-and-models"
  }
}

resource "aws_s3_bucket_public_access_block" "data" {
  bucket                  = aws_s3_bucket.data.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "data" {
  bucket = aws_s3_bucket.data.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "data" {
  bucket = aws_s3_bucket.data.id
  versioning_configuration {
    status = "Enabled"
  }
}

# ---------------------------------------------------------------------------
# Upload du dataset initial (simulation EMR) — silver/features/dt=YYYY-MM-DD/
# ---------------------------------------------------------------------------
resource "aws_s3_object" "features_initial" {
  bucket = aws_s3_bucket.data.id
  key    = "silver/features/customer_churn_features.csv"
  source = "${path.module}/../data/customer_churn_features.csv"
  etag   = filemd5("${path.module}/../data/customer_churn_features.csv")
}

# ---------------------------------------------------------------------------
# Upload du dataset d'inférence (batch périodique simulant les nouveaux clients)
# ---------------------------------------------------------------------------
resource "aws_s3_object" "features_inference" {
  bucket = aws_s3_bucket.data.id
  key    = "silver/inference/customer_churn_features.csv"
  source = "${path.module}/../data/customer_churn_inference.csv"
  etag   = filemd5("${path.module}/../data/customer_churn_inference.csv")
}

# ---------------------------------------------------------------------------
# Upload de la couche gold (agrégats EMR : churn par partner × state × gender × age)
# Consommé par le dashboard pour la vue analytics historique.
# ---------------------------------------------------------------------------
resource "aws_s3_object" "gold_aggregates" {
  bucket       = aws_s3_bucket.data.id
  key          = "gold/customer_churn_gold.csv"
  source       = "${path.module}/../data/customer_churn_gold.csv"
  etag         = filemd5("${path.module}/../data/customer_churn_gold.csv")
  content_type = "text/csv"
}

# ---------------------------------------------------------------------------
# Upload des notebooks dans S3 (puis lifecycle config les copie dans le notebook)
# ---------------------------------------------------------------------------
resource "aws_s3_object" "notebook_training" {
  bucket = aws_s3_bucket.data.id
  key    = "code/notebooks/xgboost_churn_training.ipynb"
  source = "${path.module}/../notebooks/xgboost_churn_training.ipynb"
  etag   = filemd5("${path.module}/../notebooks/xgboost_churn_training.ipynb")
}

resource "aws_s3_object" "notebook_inference" {
  bucket = aws_s3_bucket.data.id
  key    = "code/notebooks/xgboost_churn_inference.ipynb"
  source = "${path.module}/../notebooks/xgboost_churn_inference.ipynb"
  etag   = filemd5("${path.module}/../notebooks/xgboost_churn_inference.ipynb")
}
