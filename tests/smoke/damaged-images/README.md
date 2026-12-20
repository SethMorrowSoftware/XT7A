# Damaged pictures

Input for `tests/smoke/damaged-images.lc`, which the server engine runs in
CI (`tools/ci/check_build_output.py --server-test`). They are OXT-Beyond's
(its `tests/lcs-input-files/damaged-images`, made by its `make-damaged.py`),
the damage its file import fuzzer found in the picture readers, made on
purpose; the `whole.*` pictures are undamaged ones, which must load as
before. The fixes are OXT-Beyond's too, ported to XT7-A's engine
(`engine/src/ijpg.cpp`, `igif.cpp`, `ibmp.cpp`, `irle.cpp`, `mcio.cpp`).

What OXT Lite 7's engine (XT7-A before the fixes, Linux x86_64 server
engine) did with each, and what it does now:

| File | What it is | Before | Now |
| --- | --- | --- | --- |
| `whole.png`, `.jpg`, `.gif`, `.bmp` | whole pictures | loaded | loaded, the same pixels |
| `ends-in-a-table.jpg` | a JPEG cut in its first quantisation table | crashed | refused |
| `ends-in-its-profile.jpg` | a JPEG cut in its colour profile | hung | refused |
| `ends-in-its-pixels.jpg` | a JPEG cut in its pixels | refused | refused |
| `long-ends-in-its-pixels.jpg` | a longer JPEG cut in its pixels | refused, after reading past its buffer | refused |
| `too-many-colours.bmp` | a BMP whose header says 4294902015 colours | hung | not taken |
| `300-colours.bmp` | a BMP with more colours than its pixels can use | loaded | loaded, the same |
| `pixels-past-its-colours.bmp` | a BMP with pixels that name no colour of its table | loaded, one pixel from stray memory (97,99,32) | loaded, that pixel 0 |
| `rle-without-colours.bmp` | an RLE BMP with no colour table | crashed | loaded, no colours |
| `very-wide.bmp` | a whole RLE BMP 524,292 pixels wide | crashed (signal 11) | loaded |
| `very-tall.bmp` | an RLE BMP 120,000,000 pixels high | crashed | not taken |
| `last-block-too-long.gif` | a GIF whose last block runs past its end | hung | refused |
| `ends-in-an-extension.gif` | a GIF cut where its first extension starts | crashed | refused |
| `ends-after-its-pixels.gif` | a GIF without its last 2 bytes | refused | refused |
| `ends-early.xbm` | an XBM cut after its first pixel byte | crashed | not taken |
| `ends-early.xpm` | an XPM cut after its first line | crashed | not taken |

"Refused": the image keeps the data but `the imageData` fails, as for any
picture the engine cannot decode. The test leaves out a refused picture's
size: where its header could not be read, the width and height are
whatever the decoder had, which differs between platforms. "Not taken": the image does not take the
data at all.
