import os
import logging
from datetime import datetime
from flask import Flask, request, jsonify

app = Flask(__name__)

LOG_DIR = "/app/logs"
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
    data = request.get_json(force=True)
    message = data.get("message", "")
    timestamp = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    log_entry = f"[{timestamp}] {message}\n"
    with open(LOG_FILE, "a") as f:
        f.write(log_entry)
    logger.info("POST /log — recorded: %s", message)
    return jsonify({"status": "logged", "message": message})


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
