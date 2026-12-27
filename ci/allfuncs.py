# Calls every Tesseract-owned string path under ASan. Prints one line per path.
import tesserocr as t
from PIL import Image, ImageDraw
from tesserocr import PyTessBaseAPI, RIL

img = Image.new('L', (420, 90), 255)
ImageDraw.Draw(img).text((10, 30), "HELLO WORLD 123", fill=0)
w, h = img.size
bad = 0

def run(label, fn):
    global bad
    try:
        v = fn()
        print(f"OK {label} len={len(v) if hasattr(v, '__len__') else v}")
    except Exception as e:
        bad += 1
        print(f"FAIL {label} {type(e).__name__}: {e}")

run("tesseract_version", lambda: t.tesseract_version())
run("image_to_text", lambda: t.image_to_text(img, lang='eng'))
with PyTessBaseAPI(lang='eng') as api:
    api.SetImage(img)
    run("GetUTF8Text", lambda: api.GetUTF8Text())
    run("GetHOCRText", lambda: api.GetHOCRText(0))
    run("GetTSVText", lambda: api.GetTSVText(0))
    run("GetBoxText", lambda: api.GetBoxText(0))
    run("GetUNLVText", lambda: api.GetUNLVText())
    run("TesseractRect", lambda: api.TesseractRect(img.tobytes(), 1, w, 0, 0, w, h))
    def iter_text():
        it = api.GetIterator()
        return it.GetUTF8Text(RIL.WORD)
    run("ResultIterator.GetUTF8Text", iter_text)
    def iter_truth():
        it = api.GetIterator()
        return it.WordTruthUTF8Text()
    run("WordTruthUTF8Text", iter_truth)
    def iter_normed():
        it = api.GetIterator()
        return it.WordNormedUTF8Text()
    run("WordNormedUTF8Text", iter_normed)
print(f"RESULT calls_failed={bad}")
raise SystemExit(1 if bad else 0)
