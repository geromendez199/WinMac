#!/bin/bash
# Small, noninteractive path/runtime/space check used by WinMac.app.
set -u

ROOT="${WINMAC_PREFLIGHT_ROOT:-$(cd "$(dirname "$0")/../../.." && pwd)}"
CONFIG="${WINMAC_CONFIG:-$ROOT/winmac.toml}"
PREFIX="${WINEPREFIX:-}"
if [ -z "$PREFIX" ]; then
  if [ "${WINMAC_WINE_ARM64:-0}" = 1 ]; then
    arm64_cache="$HOME/Library/Caches/winmac-macos-arm64/target"
    if [ "${WINMAC_ARM64_TRANSLATOR:-}" = crossarch ]; then
      candidates=("$ROOT/target/wineprefix-arm64-play-crossarch" "$arm64_cache/wineprefix-arm64-play-crossarch" \
                  "$ROOT/target/wineprefix-arm64-play" "$arm64_cache/wineprefix-arm64-play")
    else
      candidates=("$ROOT/target/wineprefix-arm64-play" "$arm64_cache/wineprefix-arm64-play" \
                  "$ROOT/target/wineprefix-arm64-play-crossarch" "$arm64_cache/wineprefix-arm64-play-crossarch")
    fi
    for candidate in "${candidates[@]}"; do
      [ -d "$candidate" ] && { PREFIX="$candidate"; break; }
    done
    [ -n "$PREFIX" ] || PREFIX="$ROOT/target/wineprefix-arm64-play"
  else
    PREFIX="$ROOT/target/wineprefix-play"
  fi
fi

toml_path() {
  local wanted="$1" in_paths=0 line key value
  [ -r "$CONFIG" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%%#*}"
    line="$(printf '%s' "$line" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
    case "$line" in
      '[paths]') in_paths=1; continue ;;
      '['*) in_paths=0; continue ;;
    esac
    [ "$in_paths" = 1 ] || continue
    case "$line" in *=*)
      key="${line%%=*}"
      key="$(printf '%s' "$key" | sed 's/[[:space:]]*$//')"
      [ "$key" = "$wanted" ] || continue
      value="${line#*=}"
      value="$(printf '%s' "$value" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
      case "$value" in
        "'"*"'") value="${value#\'}"; value="${value%\'}" ;;
        '"'*'"') value="${value#\"}"; value="${value%\"}" ;;
      esac
      printf '%s\n' "$value"
      return 0
      ;;
    esac
  done < "$CONFIG"
}

host_path() {
  local value="$1"
  case "$value" in
    '~') value="$HOME" ;;
    '~/'*) value="$HOME/${value#\~/}" ;;
    [Zz]:\\*|[Zz]:/*) value="${value#?:}"; value="${value//\\/\/}"; value="/${value#/}" ;;
    [Cc]:\\*|[Cc]:/*) value="${value#?:}"; value="${value//\\/\/}"; value="$PREFIX/drive_c/${value#/}" ;;
    [A-Za-z]:\\*|[A-Za-z]:/*) return 2 ;;
  esac
  case "$value" in /*) ;; *) value="$ROOT/$value" ;; esac
  printf '%s\n' "$value"
}

default_dir() {
  local name="$1" base user_dir
  if [ -n "${LOCALAPPDATA:-}" ]; then
    base="$(host_path "$LOCALAPPDATA")" || return 2
    printf '%s/winmac/%s\n' "${base%/}" "$name"
    return
  fi
  user_dir="$PREFIX/drive_c/users/crossover"
  if [ ! -d "$user_dir" ] && [ -n "${USER:-}" ] && [ -d "$PREFIX/drive_c/users/$USER" ]; then
    user_dir="$PREFIX/drive_c/users/$USER"
  fi
  if [ -d "$PREFIX/drive_c/users" ]; then
    printf '%s/AppData/Local/winmac/%s\n' "$user_dir" "$name"
  else
    base="${XDG_CACHE_HOME:-$HOME/.cache}"
    printf '%s/winmac/%s\n' "${base%/}" "$name"
  fi
}

resolve_dir() {
  local env_name="$1" config_name="$2" leaf="$3" value
  value="${!env_name:-}"
  [ -n "$value" ] || value="$(toml_path "$config_name")"
  [ -n "$value" ] || { default_dir "$leaf"; return; }
  host_path "$value"
}

cache_dir="$(resolve_dir WINMAC_CACHE_DIR cache_dir cache)" || {
  echo "cache_dir usa una ruta Windows no montada. En winmac.toml, use la ruta POSIX de macOS para cache_dir." >&2
  exit 1
}
data_dir="$(resolve_dir WINMAC_DATA_DIR data_dir data)" || {
  echo "data_dir usa una ruta Windows no montada. En winmac.toml, use la ruta POSIX de macOS para data_dir." >&2
  exit 1
}

case "${1:-check}" in
  path)
    case "${2:-}" in cache) printf '%s\n' "$cache_dir" ;; data) printf '%s\n' "$data_dir" ;; *) exit 2 ;; esac
    exit 0
    ;;
  check) ;;
  *) echo "usage: $0 [check|path cache|path data]" >&2; exit 2 ;;
esac

game_dir="${WINMAC_PREFLIGHT_GAME_DIR:-}"
game_exe="${WINMAC_PREFLIGHT_EXE:-}"
if [ -z "$game_dir" ] || [ ! -d "$game_dir" ]; then
  echo "No se encuentra game_dir: $game_dir. En WinMac.app, vuelva a elegir la carpeta que contiene el .exe del juego." >&2
  exit 1
fi
if [ -z "$game_exe" ] || [ ! -f "$game_exe" ] || [ ! -r "$game_exe" ]; then
  echo "No se puede leer el ejecutable: $game_exe. Elija el .exe de su copia de Xbox Series en la carpeta del juego." >&2
  exit 1
fi

wine="${WINE:-}"
if [ -z "$wine" ]; then
  if [ "${WINMAC_WINE_ARM64:-0}" = 1 ]; then
    for candidate in "$ROOT/target/wine-arm64/bin/wine" "$HOME/Library/Caches/winmac-macos-arm64/target/wine-arm64/bin/wine"; do
      [ -x "$candidate" ] && { wine="$candidate"; break; }
    done
  else
    for candidate in "$ROOT/target/wine-cx/bin/wine" "$HOME/Library/Caches/winmac-macos/target/wine-cx/bin/wine"; do
      [ -x "$candidate" ] && { wine="$candidate"; break; }
    done
  fi
fi
if [ -z "$wine" ] || [ ! -x "$wine" ]; then
  echo "No se encontró el runtime de Wine/CrossOver requerido. Abra WinMac.app → Setup y termine la instalación del engine, o configure WINE con un ejecutable Wine válido." >&2
  exit 1
fi

for item in "$cache_dir" "$data_dir"; do
  parent="$item"
  while [ ! -e "$parent" ] && [ "$parent" != / ]; do parent="$(dirname "$parent")"; done
  if [ ! -d "$parent" ] || [ ! -r "$parent" ] || [ ! -w "$parent" ]; then
    echo "La ruta de configuración no es accesible: $item. Corrija WINMAC_CACHE_DIR/WINMAC_DATA_DIR o los permisos de su carpeta padre." >&2
    exit 1
  fi
done

lock="$cache_dir/shaders/.winmac-pipeline-cache.lock"
lsof_bin="${WINMAC_PREFLIGHT_LSOF:-/usr/sbin/lsof}"
if [ -e "$lock" ]; then
  if [ ! -x "$lsof_bin" ]; then
    echo "No se pudo comprobar si el caché está en uso: falta lsof. Instale/recupere las herramientas de línea de comandos de macOS y vuelva a intentar." >&2
    exit 1
  fi
  holder="$("$lsof_bin" -t "$lock" 2>/dev/null || true)"
  if [ -n "$holder" ]; then
    echo "Otro proceso está usando el caché de shaders ($cache_dir). Cierre la otra instancia de WinMac y vuelva a intentar." >&2
    exit 1
  fi
fi

volume="$cache_dir"
while [ ! -e "$volume" ] && [ "$volume" != / ]; do volume="$(dirname "$volume")"; done
free_kb="$(df -Pk "$volume" 2>/dev/null | awk 'NR == 2 {print $4}')"
if [ -n "$free_kb" ]; then
  threshold="${WINMAC_CACHE_WARN_FREE_GB:-16}"
  case "$threshold" in *[!0-9]*|'') threshold=16 ;; esac
  free_gb=$((free_kb / 1048576))
  if [ "$free_gb" -lt "$threshold" ]; then
    echo "WARN: Quedan ${free_gb} GB libres en el volumen del caché (umbral: ${threshold} GB). Libere espacio o cambie WINMAC_CACHE_WARN_FREE_GB; puede continuar si lo desea." >&2
    exit 3
  fi
fi
echo "Preflight OK: game_dir, Wine, cache_dir y data_dir accesibles; ${cache_dir}"
