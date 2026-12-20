#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p Art .context/tmp
uv venv --allow-existing --python 3.13 .context/tmp/py
py=.context/tmp/py/bin/python
uv pip install --python "$py" numpy==2.5.5 pillow==13.0.0 scipy==1.18.1
"$py" Tools/materials.py
"$py" Tools/botany.py
"$py" Tools/icon.py
