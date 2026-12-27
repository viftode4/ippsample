# Per-thread PyTessBaseAPI stress: each thread owns its own API instance (documented-safe use).
# Reports any exception or sanitizer error; prints one RESULT line.
import sys, threading, traceback
from PIL import Image, ImageDraw
from tesserocr import PyTessBaseAPI
N_THREADS = int(sys.argv[1]) if len(sys.argv) > 1 else 8
N_ITER = int(sys.argv[2]) if len(sys.argv) > 2 else 40
img = Image.new("RGB", (400, 80), "white")
ImageDraw.Draw(img).text((10, 20), "HELLO SLIME 123", fill="black")
errors = []
counts = {"ok": 0}
lock = threading.Lock()
def worker(i):
    try:
        for _ in range(N_ITER):
            with PyTessBaseAPI(lang="eng") as api:
                api.SetImage(img)
                text = api.GetUTF8Text()
                with lock:
                    counts["ok"] += 1
    except BaseException:
        with lock:
            errors.append(f"thread {i}: " + traceback.format_exc(limit=3))
ts = [threading.Thread(target=worker, args=(i,)) for i in range(N_THREADS)]
for t in ts: t.start()
for t in ts: t.join()
print(f"RESULT threads={N_THREADS} iters={N_ITER} ok={counts['ok']} errors={len(errors)}")
for e in errors[:5]: print(e)
sys.exit(1 if errors else 0)
