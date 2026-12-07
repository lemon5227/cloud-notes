FROM python:3.13-slim
LABEL org.opencontainers.image.title=cloud-notes
WORKDIR /srv
# Dependencies first: this layer is rebuilt only when requirements.txt changes.
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY app/ app/
ENV PYTHONUNBUFFERED=1
# The pipeline passes the Git commit SHA here. It changes on every commit, so
# it comes last: the layers above stay cached.
ARG APP_VERSION=dev
ENV APP_VERSION=$APP_VERSION
USER nobody
EXPOSE 8000
# Two worker processes; the access log goes to stdout (`docker compose logs web`).
CMD ["gunicorn", "--bind", "0.0.0.0:8000", "--workers", "2", "--access-logfile", "-", "app:create_app()"]
