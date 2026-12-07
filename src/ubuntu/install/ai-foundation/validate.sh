#!/usr/bin/env bash
set -Eeuo pipefail

export PATH="/opt/skylus/ai-foundation/venv/bin:/usr/local/gromacs/bin:/usr/local/cuda-12.8/bin:$PATH"

MODE="${1:-cpu}"

python -m pip check
python --version
jupyter lab --version

echo "========== ai-foundation VALIDATION =========="
python <<'PY'
import numpy
import pandas
import sklearn
import xgboost
import mlflow
import statsmodels

from sklearn.datasets import load_iris
from sklearn.ensemble import RandomForestClassifier

X, y = load_iris(return_X_y=True)

model = RandomForestClassifier(
    n_estimators=20,
    random_state=42
).fit(X,y)

assert model.score(X,y) > 0.9

print("Machine learning training: PASS")
PY
mlflow --version
echo "APPLICATION VALIDATION: PASS"
