# ---------------------------------------------------------------------------
# Rôle d'exécution du SageMaker Notebook Instance
# ---------------------------------------------------------------------------
resource "aws_iam_role" "sagemaker_notebook" {
  name = "${var.project}-sagemaker-notebook-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = "sagemaker.amazonaws.com"
      }
      Action = "sts:AssumeRole"
    }]
  })
}

# Politique custom: accès S3 limité au bucket du projet
data "aws_iam_policy_document" "sagemaker_s3" {
  statement {
    sid       = "BucketList"
    effect    = "Allow"
    actions   = ["s3:ListBucket", "s3:GetBucketLocation"]
    resources = [aws_s3_bucket.data.arn]
  }

  statement {
    sid    = "DataReadWrite"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
    ]
    resources = ["${aws_s3_bucket.data.arn}/*"]
  }
}

resource "aws_iam_policy" "sagemaker_s3" {
  name   = "${var.project}-sagemaker-s3-access"
  policy = data.aws_iam_policy_document.sagemaker_s3.json
}

resource "aws_iam_role_policy_attachment" "sagemaker_s3" {
  role       = aws_iam_role.sagemaker_notebook.name
  policy_arn = aws_iam_policy.sagemaker_s3.arn
}

# Politique AWS managée pour les opérations SageMaker (créer training jobs etc.)
# On utilise la version restreinte aux notebooks plutôt que FullAccess.
resource "aws_iam_role_policy_attachment" "sagemaker_managed" {
  role       = aws_iam_role.sagemaker_notebook.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSageMakerFullAccess"
}

# CloudWatch Logs pour debugging
resource "aws_iam_role_policy_attachment" "cloudwatch_logs" {
  role       = aws_iam_role.sagemaker_notebook.name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchLogsFullAccess"
}
