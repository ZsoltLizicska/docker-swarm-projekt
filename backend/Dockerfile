# Saját backend image – rögzített alap-image verzióval
FROM python:3.12.7-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /app

# Előbb csak a függőségek -> jobb réteg-gyorsítótárazás
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY app.py .

# Ne rootként fusson
RUN useradd --system --uid 10001 appuser
USER appuser

EXPOSE 5000

# A healthcheck a stack.yml-ben is szerepel; ez az alapértelmezett
HEALTHCHECK --interval=10s --timeout=3s --start-period=20s --retries=3 \
  CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:5000/api/health', timeout=2)" || exit 1

CMD ["gunicorn", "--bind", "0.0.0.0:5000", "--workers", "2", "--access-logfile", "-", "app:app"]
