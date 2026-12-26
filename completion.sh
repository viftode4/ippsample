#!/bin/bash
# Completion check for PR 320 (#319). Usage: completion.sh SRC_DIR LABEL JOBS
# Same ASan build and reporter burst as trim-count.sh, but waits until every
# submitted job has a terminal event (completed/aborted/canceled) or 300 s pass.
# Counts distinct job ids: submitted, started, terminal, pending (= submitted - terminal).
set -u
SRC="$(cd "$1" && pwd)"; LABEL="$2"; JOBS="${3:-120}"
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$HERE/completion-$LABEL"; rm -rf "$OUT"; mkdir -p "$OUT"
cd "$SRC" || exit 2
if [ ! -x server/ippserver ]; then
  CC="gcc -fsanitize=address -fsanitize-recover=address -g" ./configure >"$OUT/cfg.log" 2>&1 || { echo "configure failed"; exit 2; }
  make -j2 >"$OUT/make.log" 2>&1 || { echo "make failed"; tail -20 "$OUT/make.log"; exit 2; }
fi
export LD_LIBRARY_PATH="$SRC/libcups/cups"
export ASAN_OPTIONS=detect_leaks=0:fast_unwind_on_malloc=0:halt_on_error=0
PORT=$((8700 + RANDOM % 200))
echo "BUILD_OK label=$LABEL sha=$(git rev-parse --short HEAD) jobs=$JOBS"
for i in 1 2 3; do
  CONF="$OUT/conf$i"; DATA="$OUT/data$i"
  rm -rf "$CONF" "$DATA"; mkdir -p "$CONF/print" "$DATA"
  printf 'MaxCompletedJobs 2\n' > "$CONF/system.conf"
  printf 'Command /bin/true\n' > "$CONF/print/fast.conf"
  taskset -c 0 ./server/ippserver -C "$CONF" -p $PORT --no-dns-sd -d "$DATA" -vvvv > "$OUT/server$i.log" 2>&1 &
  pid=$!
  for w in $(seq 1 100); do (echo > /dev/tcp/127.0.0.1/$PORT) 2>/dev/null && break; sleep 0.1; done
  python3 -I "$HERE/uaf.py" --port $PORT --jobs "$JOBS" > "$OUT/client$i.log" 2>&1 || true
  t0=$(date +%s)
  while :; do
    term=$(grep 'message="Job \(completed\|aborted\|canceled\)' "$OUT/server$i.log" | sed -n 's/.*job=0x[0-9a-f]*(\([0-9]*\)).*/\1/p' | sort -u | wc -l)
    [ "$term" -ge "$JOBS" ] && break
    [ $(( $(date +%s) - t0 )) -ge 300 ] && break
    sleep 5
  done
  kill -9 $pid 2>/dev/null; wait $pid 2>/dev/null
  submitted=$JOBS
  started=$(grep -o 'Starting job [0-9]*\.' "$OUT/server$i.log" | sort -u | wc -l)
  terminal=$(grep 'message="Job \(completed\|aborted\|canceled\)' "$OUT/server$i.log" | sed -n 's/.*job=0x[0-9a-f]*(\([0-9]*\)).*/\1/p' | sort -u | wc -l)
  uaf=$(grep -c 'heap-use-after-free' "$OUT/server$i.log")
  echo "RUN $i label=$LABEL submitted=$submitted started_distinct=$started terminal_distinct=$terminal pending=$((submitted - terminal)) uaf_reports=$uaf"
done
