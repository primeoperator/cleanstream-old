#!/usr/bin/env bash
set -Eeuo pipefail

# Optional bridge for RTMP/SRT ingest that carries AAC audio.
# Video is copied without re-encoding; AAC is transcoded to Opus so browsers can receive audio over WebRTC.
# MediaMTX serves the published clean-web path via WHEP.

SOURCE_RTSP_URL="${SOURCE_RTSP_URL:-rtsp://127.0.0.1:8554/clean-raw}"
DESTINATION_RTSP_URL="${DESTINATION_RTSP_URL:-rtsp://127.0.0.1:8554/clean-web}"
AUDIO_BITRATE="${AUDIO_BITRATE:-128k}"

if ! command -v ffmpeg >/dev/null 2>&1; then
  echo "ERROR: ffmpeg is not installed or not on PATH." >&2
  exit 2
fi

exec ffmpeg -hide_banner -loglevel warning \
  -rtsp_transport tcp -i "${SOURCE_RTSP_URL}" \
  -map 0:v:0 -map '0:a:0?' \
  -c:v copy \
  -c:a libopus -application lowdelay -frame_duration 20 -b:a "${AUDIO_BITRATE}" -ar 48000 -ac 2 \
  -rtsp_transport tcp -f rtsp "${DESTINATION_RTSP_URL}"
