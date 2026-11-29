#!/usr/bin/env bash
set -euo pipefail
EX2A_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ $# -eq 0 ]]; then
  printf 'Usage: environment/run.sh COMMAND [ARGS...]\n' >&2
  exit 2
fi
exec /usr/bin/env -u PYTHONHOME -u PYTHONPATH -u LD_LIBRARY_PATH \
  -u CONDA_PREFIX -u CONDA_DEFAULT_ENV -u CONDA_PROMPT_MODIFIER -u CONDA_SHLVL \
  VIRTUAL_ENV="$EX2A_ROOT/.venv" EX2A_ROOT="$EX2A_ROOT" PYTHONNOUSERSITE=1 \
  PATH="$EX2A_ROOT/environment/bin:$EX2A_ROOT/.venv/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" \
  XDG_CACHE_HOME="$EX2A_ROOT/environment/cache" \
  UV_CACHE_DIR="$EX2A_ROOT/environment/cache/uv" \
  PWNLIB_NOTERM=1 TERM="${TERM:-xterm}" "$@"
