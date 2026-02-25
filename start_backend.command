#!/bin/zsh
set -e

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
BACKEND_DIR="$PROJECT_DIR/backend"

cd "$BACKEND_DIR"

echo "[CareBridge] Starting backend from $BACKEND_DIR"

if [ ! -d ".venv" ]; then
  echo "[CareBridge] Creating virtual environment..."
  python3 -m venv .venv
fi

source .venv/bin/activate

if ! python3 -c "import fastapi" >/dev/null 2>&1; then
  echo "[CareBridge] Installing dependencies..."
  pip install -r requirements.txt
fi

echo "[CareBridge] Backend running at http://0.0.0.0:8000"
exec uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
