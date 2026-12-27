FROM docker.io/library/python:3.15-slim

# Correctifs de sécurité publiés depuis la construction de l'image de base.
RUN apt-get update && apt-get upgrade -y && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir --no-compile -r requirements.txt && pip uninstall -y pip
COPY app.py .
COPY templates templates
COPY static static

USER 10001
EXPOSE 8080
CMD ["gunicorn", "--bind", "0.0.0.0:8080", "--workers", "1", "--threads", "4", "--worker-tmp-dir", "/dev/shm", "--access-logfile", "-", "--no-control-socket", "app:app"]
