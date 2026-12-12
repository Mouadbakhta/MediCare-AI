# syntax=docker/dockerfile:1.7
# ML prediction image. Lives OUTSIDE ml/, so nothing is added to the ML team's folder.
#
#   docker build -f deploy/ml/Dockerfile -t medicare-ml ml/
#
# Prerequisite: ml/models/diabetes_risk_model.joblib exists (it is gitignored;
# CI downloads it from S3 before building).
#
# The container runs a tiny wrapper (written below) instead of app/main.py.
# main.py downloads NHANES and re-runs the whole data pipeline on every start,
# which needs S3 write access and internet. The wrapper only mounts the team's
# prediction router, so the container needs no AWS credentials.
FROM python:3.11-slim

ENV PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1
WORKDIR /srv/ml

COPY requirements.txt .
RUN python -m pip install --no-cache-dir -r requirements.txt \
    && useradd --uid 10002 --no-create-home --shell /usr/sbin/nologin ml

COPY app/ ./app/
COPY models/diabetes_risk_model.joblib ./models/diabetes_risk_model.joblib

COPY <<PYEOF /srv/ml/serve.py
from fastapi import FastAPI
from app.services.ml.routes import router

app = FastAPI(title="MediCare AI - prediction", docs_url=None, redoc_url=None)
app.include_router(router)


@app.get("/health")
def health():
    return {"status": "ok"}
PYEOF

USER ml
EXPOSE 8000

HEALTHCHECK --interval=10s --timeout=3s --start-period=30s --retries=6 \
    CMD ["python", "-c", "from urllib.request import urlopen; urlopen('http://127.0.0.1:8000/health', timeout=2).close()"]

CMD ["python", "-m", "uvicorn", "serve:app", "--host", "0.0.0.0", "--port", "8000", "--workers", "1"]
