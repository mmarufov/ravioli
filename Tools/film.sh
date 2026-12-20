#!/bin/bash
set -euo pipefail
mkdir -p "$2"
"$1/Contents/MacOS/Pool" --replay "$2" "${3:-film}" "${4:-600}" | ffmpeg -v error -y -f rawvideo -pix_fmt bgra -s 1440x900 -framerate 60 -i - -c:v libx264 -threads 5 -preset veryfast -crf 16 -pix_fmt yuv420p -movflags +faststart "$2/silent.mp4"
if [ -s "$2/mix.f32" ]; then
    ffmpeg -v error -y -i "$2/silent.mp4" -f f32le -ar 48000 -ac 2 -i "$2/mix.f32" -c:v copy -c:a aac -b:a 256k -movflags +faststart "$2/film.mp4"
fi
