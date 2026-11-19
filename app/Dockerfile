FROM python:3.12-slim

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY app.py .

RUN useradd -m appuser
USER appuser

EXPOSE 5000
CMD ["gunicorn", "--preload", "--bind", "0.0.0.0:5000", "--workers", "2", "--graceful-timeout", "3", "--timeout", "10", "app:app"]
