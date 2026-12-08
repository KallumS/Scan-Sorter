# The detector's Python prototype

The photo detector was worked out here first, in Python with numpy, because
the Linux container Claude works in has no Swift. `PhotoDetector.swift` is a
port of `detect.py`; the thresholds were tuned on these scans.

- `gen.py` paints three synthetic scans (three tilted photos on white, the
  same on black, a photo in the corner plus a white-bordered print).
- `detect.py SENSITIVITY FILE...` prints each photo found: area, fill, angle,
  width and height in scan pixels (before the edge trim), the thresholds and
  the background.
- `over.py` measures how much the mask overshoots a photo's true edge (about
  2-3 pixels a side at analysis size), which is why the detector trims 2.5
  pixels before the user's Edge trim.

```bash
pip install numpy pillow
```

```bash
cd tools/prototype && python3 gen.py && python3 detect.py 0.6 white3.jpg black3.jpg corner_border.jpg
```

It is a scratch copy, not kept in step with the Swift: try a change here,
then port it and let `PhotoDetectorTests` hold it.
