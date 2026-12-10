FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    CONFIG_PATH=/app/data/config.json

WORKDIR /app

COPY requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt

# Explicit runtime allowlist. Never copy local data, credentials, backups or VCS state.
COPY main.py workspace.py workspace_api.py project_access.py git_workflow.py sandbox_runner.py terminal_sessions.py relay_manager.py ddns.py micro_firewall.py network_connectivity.py mdns_service.py computer_use_manager.py ./
COPY static ./static

RUN mkdir -p /app/data /app/shared_files

EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/openapi.json', timeout=3)" || exit 1

CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]
