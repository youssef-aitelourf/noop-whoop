#!/bin/sh
# Local server for the simulator, on this Mac only: http://localhost:8765
# Test account: test@example.com / mot-de-passe-de-test
# Uses OPENROUTER_API_KEY from the .env at the root of the repository, when it is an OpenRouter key.
set -eu
cd "$(dirname "$0")/.."

export DATABASE_PATH=build/dev.db FOODS_PATH=build/foods.db BACKUPS_DIR=build/backups RAW_DIR=build/raw
if [ -f ../.env ]; then
    OPENROUTER_API_KEY=$(sed -n 's/^OPENROUTER_API_KEY=\(sk-or-.*\)$/\1/p' ../.env)
    export OPENROUTER_API_KEY
    [ -n "$OPENROUTER_API_KEY" ] || echo "No OpenRouter key in .env: sentences are disabled."
fi

python="uv run --no-project --python 3.12 --with-requirements requirements.txt"
if [ ! -f "$DATABASE_PATH" ]; then
    echo mot-de-passe-de-test | $python python -m app.admin create-user --email test@example.com
fi
exec $python uvicorn app.main:create_app --factory --no-access-log --host 127.0.0.1 --port 8765
