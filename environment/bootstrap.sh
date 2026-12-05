#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
PYTHON_BIN="${PYTHON_BIN:-python3.12}"

if ! command -v "$PYTHON_BIN" >/dev/null 2>&1; then
  printf 'Missing %s. Install Python 3.12 and its venv support first.\n' "$PYTHON_BIN" >&2
  exit 1
fi
if [[ "$(uname -m)" != "x86_64" ]]; then
  printf 'This setup expects an x86-64 Linux host with i386 execution support.\n' >&2
  exit 1
fi
if [[ ! -x /usr/bin/setarch ]]; then
  printf 'Missing /usr/bin/setarch (provided by util-linux).\n' >&2
  exit 1
fi

cd "$ROOT"
for runtime_file in \
  environment/sysroot/usr/lib32/ld-linux.so.2 \
  environment/sysroot/usr/lib32/libc.so.6 \
  environment/runtime64-glibc223/lib/x86_64-linux-gnu/ld-linux-x86-64.so.2 \
  environment/runtime64-glibc223/lib/x86_64-linux-gnu/libc.so.6; do
  if [[ ! -f "$runtime_file" ]]; then
    printf 'Missing tracked runtime file: %s\n' "$runtime_file" >&2
    exit 1
  fi
done

if "$PYTHON_BIN" -m ensurepip --version >/dev/null 2>&1; then
  "$PYTHON_BIN" -m venv .venv
  .venv/bin/python -m pip install -r environment/requirements.txt
  .venv/bin/python -m pip check
else
  printf 'ensurepip is unavailable for %s; creating a venv and bootstrapping pip from another interpreter.\n' "$PYTHON_BIN"
  "$PYTHON_BIN" -m venv --without-pip .venv

  PIP_BOOTSTRAP_PYTHON="${PIP_BOOTSTRAP_PYTHON:-}"
  if [[ -z "$PIP_BOOTSTRAP_PYTHON" ]]; then
    for candidate in python python3 python3.13 python3.12; do
      if command -v "$candidate" >/dev/null 2>&1 \
        && "$candidate" -m pip --version >/dev/null 2>&1; then
        PIP_BOOTSTRAP_PYTHON="$candidate"
        break
      fi
    done
  fi
  if [[ -z "$PIP_BOOTSTRAP_PYTHON" ]] \
    || ! command -v "$PIP_BOOTSTRAP_PYTHON" >/dev/null 2>&1 \
    || ! "$PIP_BOOTSTRAP_PYTHON" -m pip --version >/dev/null 2>&1; then
    printf 'Could not find a Python interpreter with pip to bootstrap .venv.\n' >&2
    printf 'Install python3.12-venv or set PIP_BOOTSTRAP_PYTHON to a Python interpreter with pip.\n' >&2
    exit 1
  fi

  "$PIP_BOOTSTRAP_PYTHON" -m pip --python .venv/bin/python install pip -r environment/requirements.txt
  "$PIP_BOOTSTRAP_PYTHON" -m pip --python .venv/bin/python check
fi
.venv/bin/python environment/prepare_classroom.py
