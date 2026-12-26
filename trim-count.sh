#!/bin/bash
# Trim-path counter for ippsample #319. Usage: trim-count.sh SRC_DIR LABEL JOBS
# Per run: completed = "Job completed." lines, removed = "Removing job" lines (history trim),
# uaf = heap-use-after-free reports. Same reporter burst (uaf.py), ASan, one CPU, 5 restarts.
set -u
SRC="$(cd "$1" && pwd)"; LABEL="$2"; JOBS="${3:-400}"
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$HERE/trim-$LABEL"; rm -rf "$OUT"; mkdir -p "$OUT"
cd "$SRC" || exit 2
if [ ! -x server/ippserver ] || [ "${REBUILD:-0}" = 1 ]; then
  CC="gcc -fsanitize=address -fsanitize-recover=address -g" ./configure >"$OUT/cfg.log" 2>&1 || { echo "configure failed"; exit 2; }
  make -j2 >"$OUT/make.log" 2>&1 || { echo "make failed"; tail -20 "$OUT/make.log"; exit 2; }
fi
export LD_LIBRARY_PATH="$SRC/libcups/cups"
export ASAN_OPTIONS=detect_leaks=0:fast_unwind_on_malloc=0:halt_on_error=0
PORT=$((8700 + RANDOM % 200))
echo "BUILD_OK label=$LABEL sha=$(git rev-parse --short HEAD) jobs=$JOBS"
for i in 1 2 3 4 5; do
  CONF="$OUT/conf$i"; DATA="$OUT/data$i"
  rm -rf "$CONF" "$DATA"; mkdir -p "$CONF/print" "$DATA"
  printf 'MaxCompletedJobs 2\n' > "$CONF/system.conf"
  printf 'Command /bin/true\n' > "$CONF/print/fast.conf"
  taskset -c 0 ./server/ippserver -C "$CONF" -p $PORT --no-dns-sd -d "$DATA" -vvvv > "$OUT/server$i.log" 2>&1 &
  pid=$!
  for w in $(seq 1 100); do (echo > /dev/tcp/127.0.0.1/$PORT) 2>/dev/null && break; sleep 0.1; done
  python3 -I "$HERE/uaf.py" --port $PORT --jobs "$JOBS" > "$OUT/client$i.log" 2>&1 || true
  sleep 3
  kill -9 $pid 2>/dev/null; wait $pid 2>/dev/null
  completed=$(grep -c 'Job completed\.\|Job aborted\.\|Job canceled\.' "$OUT/server$i.log")
  starts=$(grep -c 'Starting job [0-9]*\.' "$OUT/server$i.log")
  removed=$(grep -c 'Removing job #' "$OUT/server$i.log")
  uaf=$(grep -c 'heap-use-after-free' "$OUT/server$i.log")
  echo "RUN $i label=$LABEL starts=$starts completed=$completed removed=$removed uaf=$uaf"
done
