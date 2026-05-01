output "bucket_name" {
  value = aws_s3_bucket.data.id
}

output "bucket_arn" {
  value = aws_s3_bucket.data.arn
}

output "sagemaker_role_arn" {
  value = aws_iam_role.sagemaker_notebook.arn
}

output "notebook_instance_name" {
  value = aws_sagemaker_notebook_instance.main.name
}

output "notebook_jupyter_url" {
  value       = "https://${aws_sagemaker_notebook_instance.main.name}.notebook.${var.region}.sagemaker.aws/lab"
  description = "URL JupyterLab du notebook (nécessite session AWS console active)"
}

output "training_data_s3_uri" {
  value = "s3://${aws_s3_bucket.data.id}/${aws_s3_object.features_initial.key}"
}

output "inference_schedule_name" {
  value       = aws_scheduler_schedule.inference.name
  description = "EventBridge Scheduler — inférence lun & jeu à 02:00 UTC"
}

output "inference_schedule_arn" {
  value = aws_scheduler_schedule.inference.arn
}

output "dashboard_url" {
  value       = "https://${aws_cloudfront_distribution.dashboard.domain_name}"
  description = "URL publique du dashboard client (HTTPS via CloudFront)"
}

output "dashboard_distribution_id" {
  value       = aws_cloudfront_distribution.dashboard.id
  description = "ID CloudFront — utiliser pour invalider le cache après mise à jour de index.html"
}
