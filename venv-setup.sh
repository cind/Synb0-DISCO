#!/bin/bash
set -Eeuo pipefail

PYTHON=${PYTHON:-python}
VENV_DIR=${1:-venv}

if [[ "$VENV_DIR" != /* ]]; then
    VENV_DIR=$(cd -- "$(dirname -- "$VENV_DIR")" && pwd)/$(basename -- "$VENV_DIR")
fi

if [[ ! -f requirements.txt ]]; then
    echo 'requirements.txt not found in the current directory' >&2
    exit 1
fi

"$PYTHON" -m venv "$VENV_DIR"
# shellcheck disable=SC1091
source "$VENV_DIR/bin/activate"
python -m pip install --upgrade pip
python -m pip install -r requirements.txt
