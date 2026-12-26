#!/bin/bash
# Double-dispatch counter for ippsample #319 (PR 320). Usage: dispatch-count.sh SRC_DIR LABEL
# Runs the reporter's burst (uaf.py, unchanged) against an ASan build of SRC_DIR,
# 5 server restarts, pinned to one CPU. Counts, per run:
#   starts   = "Starting job N." debug lines (one per thread created by serverCheckJobs)
#   distinct = distinct job ids among those lines
#   dup      = starts - distinct  (a job dispatched more than once = the bug window)
#   uaf      = heap-use-after-free reports in the server log
set -u
SRC="$(cd "$1" && pwd)"; LABEL="$2"
HERE="$(cd "$(dirname "$0")" && pwd)"
UAF="$HERE/uaf.py"
OUT="$HERE/out-$LABEL"; rm -rf "$OUT"; mkdir -p "$OUT"
cd "$SRC" || exit 2
CC="gcc -fsanitize=address -g" ./configure >"$OUT/cfg.log" 2>&1 || { echo "configure failed"; exit 2; }
make -j4 >"$OUT/make.log" 2>&1 || { echo "make failed"; tail -20 "$OUT/make.log"; exit 2; }
export LD_LIBRARY_PATH="$SRC/libcups/cups"
export ASAN_OPTIONS=detect_leaks=0:fast_unwind_on_malloc=0
PORT=8631
echo "BUILD_OK label=$LABEL sha=$(git rev-parse --short HEAD)"
for i in 1 2 3 4 5; do
  CONF="$OUT/conf$i"; DATA="$OUT/data$i"
  rm -rf "$CONF" "$DATA"; mkdir -p "$CONF/print" "$DATA"
  printf 'MaxCompletedJobs 2\n' > "$CONF/system.conf"
  printf 'Command /bin/true\n' > "$CONF/print/fast.conf"
  taskset -c 0 ./server/ippserver -C "$CONF" -p $PORT --no-dns-sd -d "$DATA" -vvvv > "$OUT/server$i.log" 2>&1 &
  pid=$!
  for w in $(seq 1 100); do (echo > /dev/tcp/127.0.0.1/$PORT) 2>/dev/null && break; sleep 0.1; done
  python3 -I "$UAF" --port $PORT --jobs 120 > "$OUT/client$i.log" 2>&1 || true
  sleep 3
  kill -9 $pid 2>/dev/null; wait $pid 2>/dev/null
  starts=$(grep -c 'Starting job [0-9]*\.' "$OUT/server$i.log")
  distinct=$(grep -o 'Starting job [0-9]*\.' "$OUT/server$i.log" | sort -u | wc -l)
  uaf=$(grep -c 'heap-use-after-free' "$OUT/server$i.log")
  echo "RUN $i label=$LABEL starts=$starts distinct=$distinct dup=$((starts - distinct)) uaf=$uaf"
done
