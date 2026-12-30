#!/bin/bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
root="$tmp/checkout"
game="$tmp/game"
cache="$tmp/cache-on-volume"
data="$tmp/data"
mkdir -p "$root/target/wine-cx/bin" "$game" "$cache/shaders" "$data" "$tmp/bin"
touch "$game/title.exe"
printf '#!/bin/sh\nexit 0\n' > "$root/target/wine-cx/bin/wine"
chmod +x "$root/target/wine-cx/bin/wine"
cat > "$root/winmac.toml" <<EOF
[paths]
cache_dir = '$cache'
data_dir = '$data'
EOF

export WINMAC_PREFLIGHT_ROOT="$root"
export WINMAC_PREFLIGHT_GAME_DIR="$game"
export WINMAC_PREFLIGHT_EXE="$game/title.exe"
export WINMAC_CONFIG="$root/winmac.toml"
export WINMAC_PREFLIGHT_LSOF="$tmp/bin/lsof"
export WINMAC_CACHE_WARN_FREE_GB=0
printf '#!/bin/sh\nexit 0\n' > "$WINMAC_PREFLIGHT_LSOF"
chmod +x "$WINMAC_PREFLIGHT_LSOF"

actual="$(bash "$repo/tools/macos/launcher/preflight.sh" path cache)"
[[ "$actual" == "$cache" ]]
actual="$(bash "$repo/tools/macos/launcher/preflight.sh" path data)"
[[ "$actual" == "$data" ]]
actual="$(WINMAC_CACHE_DIR="$tmp/environment-cache" bash "$repo/tools/macos/launcher/preflight.sh" path cache)"
[[ "$actual" == "$tmp/environment-cache" ]]
actual="$(WINMAC_CACHE_DIR="Z:$tmp/z-cache" bash "$repo/tools/macos/launcher/preflight.sh" path cache)"
[[ "$actual" == "$tmp/z-cache" ]]
bash "$repo/tools/macos/launcher/preflight.sh" check >/dev/null

if WINMAC_PREFLIGHT_EXE="$game/missing.exe" bash "$repo/tools/macos/launcher/preflight.sh" check >"$tmp/out" 2>&1; then
  echo "missing executable unexpectedly passed" >&2; exit 1
fi
grep -q 'No se puede leer el ejecutable' "$tmp/out"

printf '#!/bin/sh\necho 4242\n' > "$WINMAC_PREFLIGHT_LSOF"
chmod +x "$WINMAC_PREFLIGHT_LSOF"
touch "$cache/shaders/.winmac-pipeline-cache.lock"
if bash "$repo/tools/macos/launcher/preflight.sh" check >"$tmp/out" 2>&1; then
  echo "active shader cache unexpectedly passed" >&2; exit 1
fi
grep -q 'Cierre la otra instancia de WinMac' "$tmp/out"
rm "$cache/shaders/.winmac-pipeline-cache.lock"

cat > "$tmp/bin/df" <<'EOF'
#!/bin/sh
printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/test 1000000 999000 1000 99%% /\n'
EOF
chmod +x "$tmp/bin/df"
if PATH="$tmp/bin:/usr/bin:/bin" WINMAC_CACHE_WARN_FREE_GB=16 bash "$repo/tools/macos/launcher/preflight.sh" check >"$tmp/out" 2>&1; then
  echo "low cache space unexpectedly passed without a warning" >&2; exit 1
else
  status=$?
  [[ $status == 3 ]]
fi
grep -q 'WARN: Quedan 0 GB libres' "$tmp/out"

echo "launcher preflight shell checks passed"
