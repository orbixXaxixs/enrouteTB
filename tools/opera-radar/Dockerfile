FROM python:3.12-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt && useradd --create-home --uid 10001 radar && mkdir /data && chown radar:radar /data
COPY publish.py serve.py ./
USER radar
EXPOSE 8080
CMD ["python", "-u", "serve.py"]
