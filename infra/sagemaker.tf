# ---------------------------------------------------------------------------
# Lifecycle configuration
#   on_create : sync notebooks depuis S3 (au tout premier boot)
#   on_start  : sync incrémental (préserve les édits locaux plus récents)
#               + installe l'auto-stop après 60 min d'inactivité
# ---------------------------------------------------------------------------
locals {
  on_create_script = <<-EOT
    #!/bin/bash
    set -e
    sudo -u ec2-user -i <<'EOF'
    mkdir -p /home/ec2-user/SageMaker/notebooks
    aws s3 sync s3://${var.bucket_name}/code/notebooks/ /home/ec2-user/SageMaker/notebooks/ --exclude "*" --include "*.ipynb"
    EOF
  EOT

  # Auto-stop : script officiel AWS (https://github.com/aws-samples/amazon-sagemaker-notebook-instance-lifecycle-config-samples)
  # Coupe l'instance après IDLE_TIME secondes sans activité Jupyter (par défaut 60 min).
  on_start_script = <<-EOT
    #!/bin/bash
    set -e

    # 1) Sync incrémental S3 -> local (skip les fichiers locaux plus récents)
    sudo -u ec2-user -i <<'SYNC'
    aws s3 sync s3://${var.bucket_name}/code/notebooks/ /home/ec2-user/SageMaker/notebooks/ --exclude "*" --include "*.ipynb"
    SYNC

    # 2) Installation des dépendances + exécution conditionnelle de l'inférence.
    #    --only-binary évite la compilation source (cmake trop vieux sur AL2).
    #    xgboost<3 garantit la disponibilité d'un wheel pour Python 3.12.
    #    Le bloc tourne en arrière-plan (&) pour ne pas bloquer le démarrage de JupyterLab.
    sudo -u ec2-user -i <<'PIPINSTALL' &
    source /home/ec2-user/anaconda3/bin/activate python3
    python -c "import seaborn"   2>/dev/null || pip install --quiet --no-input --only-binary=:all: seaborn
    python -c "import xgboost"   2>/dev/null || pip install --quiet --no-input --only-binary=:all: "xgboost<3"
    python -c "import papermill" 2>/dev/null || pip install --quiet --no-input papermill

    # Inférence planifiée : s'exécute uniquement si l'instance démarre
    # dans la fenêtre du scheduler (lun=1 ou jeu=4, entre 02h et 03h UTC).
    DOW=$(date -u +%u)
    HOUR=$(date -u +%H)
    if { [ "$DOW" = "1" ] || [ "$DOW" = "4" ]; } && { [ "$HOUR" = "02" ] || [ "$HOUR" = "03" ]; }; then
      papermill \
        /home/ec2-user/SageMaker/notebooks/xgboost_churn_inference.ipynb \
        /home/ec2-user/SageMaker/notebooks/xgboost_churn_inference_$(date -u +%Y%m%dT%H%M%S).ipynb \
        --no-progress-bar --log-output \
        >> /var/log/papermill_inference.log 2>&1
    fi

    source /home/ec2-user/anaconda3/bin/deactivate
    PIPINSTALL

    # 3) Auto-stop après 60 min d'inactivité
    IDLE_TIME=3600

    cat > /home/ec2-user/autostop.py <<'PYEOF'
    import boto3, json, urllib.request, sys, os, subprocess
    from datetime import datetime, timezone

    IDLE_TIME = int(os.environ.get('IDLE_TIME', 3600))

    def get_sessions():
        req = urllib.request.urlopen('http://localhost:8443/api/sessions')
        return json.loads(req.read().decode())

    def is_idle(sessions):
        if not sessions:
            return True
        for s in sessions:
            last = s.get('kernel', {}).get('last_activity')
            if not last:
                continue
            last_dt = datetime.strptime(last, '%Y-%m-%dT%H:%M:%S.%fZ').replace(tzinfo=timezone.utc)
            elapsed = (datetime.now(timezone.utc) - last_dt).total_seconds()
            if elapsed < IDLE_TIME or s.get('kernel', {}).get('execution_state') == 'busy':
                return False
        return True

    def is_papermill_running():
        try:
            return subprocess.run(['pgrep', '-f', 'papermill'], capture_output=True).returncode == 0
        except Exception:
            return False

    if is_idle(get_sessions()) and not is_papermill_running():
        name = os.environ['NOTEBOOK_NAME']
        boto3.client('sagemaker').stop_notebook_instance(NotebookInstanceName=name)
    PYEOF

    NOTEBOOK_NAME=$(jq -r '.ResourceName' /opt/ml/metadata/resource-metadata.json)
    REGION=$(curl -s http://169.254.169.254/latest/meta-data/placement/region)

    # Cron : check toutes les 5 min
    (crontab -l 2>/dev/null; echo "*/5 * * * * IDLE_TIME=$IDLE_TIME NOTEBOOK_NAME=$NOTEBOOK_NAME AWS_DEFAULT_REGION=$REGION /usr/bin/python3 /home/ec2-user/autostop.py >> /var/log/autostop.log 2>&1") | crontab -
  EOT
}

resource "aws_sagemaker_notebook_instance_lifecycle_configuration" "lifecycle" {
  name      = "${var.project}-lifecycle"
  on_create = base64encode(local.on_create_script)
  on_start  = base64encode(local.on_start_script)
}

# ---------------------------------------------------------------------------
# Notebook Instance
# ---------------------------------------------------------------------------
resource "aws_sagemaker_notebook_instance" "main" {
  name                  = "${var.project}-notebook"
  role_arn              = aws_iam_role.sagemaker_notebook.arn
  instance_type         = var.notebook_instance_type
  volume_size           = var.notebook_volume_size
  platform_identifier   = "notebook-al2-v3"
  lifecycle_config_name = aws_sagemaker_notebook_instance_lifecycle_configuration.lifecycle.name

  tags = {
    Project = var.project
  }

  depends_on = [
    aws_s3_object.notebook_training,
    aws_s3_object.notebook_inference,
  ]
}
