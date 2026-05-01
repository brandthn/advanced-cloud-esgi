# ---------------------------------------------------------------------------
# IAM Role for EventBridge Scheduler
# Permet à EventBridge Scheduler d'appeler sagemaker:StartNotebookInstance
# sans passer par une Lambda.
# ---------------------------------------------------------------------------
resource "aws_iam_role" "eventbridge_scheduler" {
  name = "${var.project}-scheduler-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "scheduler.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "scheduler_start_notebook" {
  name = "start-notebook-instance"
  role = aws_iam_role.eventbridge_scheduler.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["sagemaker:StartNotebookInstance"]
      Resource = aws_sagemaker_notebook_instance.main.arn
    }]
  })
}

# ---------------------------------------------------------------------------
# Schedule inférence : lundi & jeudi à 02:00 UTC
# Appelle directement l'API SageMaker via le target universel aws-sdk.
# Le on_start lifecycle (sagemaker.tf) détecte la fenêtre horaire et
# exécute le notebook d'inférence via papermill.
# ---------------------------------------------------------------------------
resource "aws_scheduler_schedule" "inference" {
  name                         = "${var.project}-inference"
  schedule_expression          = "cron(0 2 ? * MON,THU *)"
  schedule_expression_timezone = "UTC"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = "arn:aws:scheduler:::aws-sdk:sagemaker:startNotebookInstance"
    role_arn = aws_iam_role.eventbridge_scheduler.arn

    input = jsonencode({
      NotebookInstanceName = aws_sagemaker_notebook_instance.main.name
    })

    retry_policy {
      # Pas de retry : si l'instance est déjà démarrée (session interactive),
      # l'appel échoue silencieusement — on ne veut pas perturber le travail.
      maximum_retry_attempts = 0
    }
  }
}
