#!/usr/bin/env bash
# Source this file, rather than executing it, for interactive lab work.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  printf 'Use: source environment/activate.sh\n' >&2
  exit 2
fi
export EX2A_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
source "$EX2A_ROOT/.venv/bin/activate"
export PATH="$EX2A_ROOT/environment/bin:$EX2A_ROOT/.venv/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
export PYTHONNOUSERSITE=1
export XDG_CACHE_HOME="$EX2A_ROOT/environment/cache"
export UV_CACHE_DIR="$EX2A_ROOT/environment/cache/uv"
unset PYTHONHOME PYTHONPATH LD_LIBRARY_PATH
printf 'EX2A Python: %s\n' "$(command -v python)"
printf 'EX2A tools:  %s\n' "$EX2A_ROOT/environment/bin"
