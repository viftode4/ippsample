# Patch tesserocr 2.13.0 sdist: release Tesseract-owned (new[]) strings with delete[].
# Leptonica-owned strings (getLeptonicaVersion/getImagelibVersions, LEPT_CALLOC = malloc) keep free().
import glob, sys
HELPER = '''cdef extern from *:
    """
    static void _tess_delete_str(char *p) { delete [] p; }
    """
    void _tess_delete_str(char *p)


cdef unicode _free_tess_str(char *text):
    """Return unicode string and release a Tesseract-allocated (new[]) buffer.
    Tesseract may return NULL (e.g. WordTruthUTF8Text with no truth); pass None through."""
    if text == NULL:
        return None
    try:
        return text
    finally:
        _tess_delete_str(text)


'''
done = []
for f in glob.glob('tesserocr/*.pyx'):
    s = open(f).read()
    anchor = "cdef unicode _free_str(char *text):"
    if anchor not in s:
        continue
    n = s.count("return _free_str(text)")
    assert n == 11, f"expected 11 Tesseract-owned call sites, found {n}"
    s = s.replace(anchor, HELPER + anchor, 1)
    s = s.replace("return _free_str(text)", "return _free_tess_str(text)")
    assert s.count("return _free_tess_str(text)") == 11
    open(f, 'w').write(s)
    done.append(f)
assert done, "no _free_str definition found"
print("patched", done)
