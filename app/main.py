import os
import logging
import time
from datetime import datetime
from flask import Flask, request, jsonify, Response
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Histogram, generate_latest

app = Flask(__name__)

LOG_DIR = os.environ.get("LOG_DIR", "/app/logs")
LOG_FILE = os.path.join(LOG_DIR, "app.log")

log_level = os.environ.get("LOG_LEVEL", "INFO").upper()
app_port = int(os.environ.get("APP_PORT", "5000"))
welcome_title = os.environ.get("WELCOME_TITLE", "Welcome to the custom app")

logging.basicConfig(
    level=getattr(logging, log_level, logging.INFO),
    format="%(asctime)s [%(levelname)s] %(message)s",
)
logger = logging.getLogger(__name__)

os.makedirs(LOG_DIR, exist_ok=True)

log_requests_total = Counter(
    "custom_app_log_requests_total",
    "Total number of POST /log requests.",
)
log_requests_success_total = Counter(
    "custom_app_log_requests_success_total",
    "Number of successful POST /log requests.",
)
log_requests_failure_total = Counter(
    "custom_app_log_requests_failure_total",
    "Number of failed POST /log requests.",
)
log_request_duration_seconds = Histogram(
    "custom_app_log_request_duration_seconds",
    "POST /log request duration in seconds.",
)


@app.route("/")
def index():
    logger.info("GET /")
    return welcome_title


@app.route("/status")
def status():
    logger.info("GET /status")
    return jsonify({"status": "ok"})


@app.route("/log", methods=["POST"])
def write_log():
    log_requests_total.inc()
    started_at = time.perf_counter()
    try:
        data = request.get_json(force=True)
        message = data.get("message", "")
        timestamp = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
        log_entry = f"[{timestamp}] {message}\n"
        with open(LOG_FILE, "a") as f:
            f.write(log_entry)
        logger.info("POST /log — recorded: %s", message)
        log_requests_success_total.inc()
        return jsonify({"status": "logged", "message": message})
    except Exception:
        log_requests_failure_total.inc()
        logger.exception("POST /log failed")
        raise
    finally:
        log_request_duration_seconds.observe(time.perf_counter() - started_at)


@app.route("/metrics")
def metrics():
    return Response(generate_latest(), mimetype=CONTENT_TYPE_LATEST)


@app.route("/logs")
def read_logs():
    logger.info("GET /logs")
    if not os.path.exists(LOG_FILE):
        return ""
    with open(LOG_FILE, "r") as f:
        return f.read()


if __name__ == "__main__":
    logger.info("Starting app on port %d", app_port)
    app.run(host="0.0.0.0", port=app_port)
