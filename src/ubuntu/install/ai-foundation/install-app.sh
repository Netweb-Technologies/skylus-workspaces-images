#!/usr/bin/env bash
set -Eeuo pipefail

python -m pip install \
    xgboost==2.1.4 \
    mlflow==2.22.0 \
    SQLAlchemy==2.0.41 \
    statsmodels==0.14.5 \
    joblib==1.4.2

mlflow --version

echo "[MLOPS] Testing SQLAlchemy compatibility"

python - <<'PYTEST'
import sqlalchemy
import mlflow

from sqlalchemy.pool import FallbackAsyncAdaptedQueuePool

print("SQLAlchemy:", sqlalchemy.__version__)
print("MLflow:", mlflow.__version__)
print("MLflow database compatibility: PASS")
PYTEST

python -m pip check
