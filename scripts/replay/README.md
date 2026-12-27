# Replaying document detection

The 10 unmodified test JPEGs and normalized corner coordinates in PagefinTests/Replay come from [SmartDoc 2015 Challenge 1 v2](https://github.com/jchazalon/smartdoc15-ch1-dataset/releases/tag/v2.0.0) under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). They are frames 15 and 45 of datasheet001 on each background. Original images remain the property of their respective authors.

Jean-Christophe Burie, Joseph Chazalon, Mickaël Coustaty, Sébastien Eskenazi, Muhammad Muzzamil Luqman, Maroua Mehri, Nibal Nayef, Jean-Marc OGIER, Sophea Prum and Marçal Rusinol. “ICDAR2015 Competition on Smartphone Document Capture and OCR (SmartDoc)”, ICDAR 2015.

The Xcode test target replays these stills through Pagefin's import path. They are excluded from the iPhone app. The scripts here measure different steps. Neither approach operates Apple's live document scanner.

## Reproduce a full run

Install Swift, Python 3, Pillow and optionally opencv-python-headless. From the repository root, run the following in a temporary directory with at least 3 GB free. A full run processes 24,889 frames. Add --stride 10 for a quicker sample.

~~~sh
root="$PWD"
dir="$(mktemp -d)"
cd "$dir"
curl -fLO https://github.com/jchazalon/smartdoc15-ch1-dataset/releases/download/v2.0.0/frames.tar.gz
echo "3acb8be143fc86c507d90d298097cba762e91a3abf7e2d35ccd5303e13a79eae  frames.tar.gz" | shasum -a 256 --check
tar xzf frames.tar.gz
python3 "$root/scripts/replay/run.py" . --out simple.csv
python3 "$root/scripts/replay/run.py" . --opencv --out contours.csv
~~~

The portable detector checks long bright-to-dark transitions and requires three supported sides. The second command uses an experimental OpenCV contour finder outside the shipped app. Both see identical 384 by 216 grayscale images. We measure how much the proposed and labeled regions overlap, divided by the area covered by either one, in camera coordinates. SmartDoc's official score also corrects perspective. Treat this as an internal regression check. The many adjacent frames are correlated. A clip with one good frame does not guarantee a successful automatic capture.
