#!/usr/bin/env bash
set -Eeuo pipefail

# Server-side advertising branch. The input must be H.264 + Opus (WHIP from OBS is recommended).
# This process adds one of three transparent PNG campaigns and publishes the ad version to Twitch/Kick.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ASSET_DIR="${ASSET_DIR:-${ROOT_DIR}/assets}"
CLEAN_RTSP_URL="${CLEAN_RTSP_URL:-rtsp://127.0.0.1:8554/clean}"
DESTINATION_RTMP_URL="${DESTINATION_RTMP_URL:-}"
VIDEO_ENCODER="${VIDEO_ENCODER:-h264_nvenc}"
VIDEO_BITRATE="${VIDEO_BITRATE:-6000k}"
BUFFER_SIZE="${BUFFER_SIZE:-12000k}"
FPS="${FPS:-60}"
KEYFRAME_SECONDS="${KEYFRAME_SECONDS:-2}"

if [[ -z "${DESTINATION_RTMP_URL}" ]]; then
  echo "ERROR: Set DESTINATION_RTMP_URL to the platform RTMP ingest URL including its stream key." >&2
  exit 2
fi
for file in banner-01.png banner-02.png banner-03.png; do
  if [[ ! -s "${ASSET_DIR}/${file}" ]]; then
    echo "ERROR: Missing overlay asset: ${ASSET_DIR}/${file}" >&2
    exit 2
  fi
done
if ! command -v ffmpeg >/dev/null 2>&1; then
  echo "ERROR: ffmpeg is not installed or not on PATH." >&2
  exit 2
fi

GOP=$((FPS * KEYFRAME_SECONDS))
COMMON_INPUT=(
  -hide_banner -loglevel warning
  -thread_queue_size 1024 -rtsp_transport tcp -i "${CLEAN_RTSP_URL}"
  -loop 1 -framerate "${FPS}" -i "${ASSET_DIR}/banner-01.png"
  -loop 1 -framerate "${FPS}" -i "${ASSET_DIR}/banner-02.png"
  -loop 1 -framerate "${FPS}" -i "${ASSET_DIR}/banner-03.png"
)
FILTER="[0:v]setpts=PTS-STARTPTS[base];[base][1:v]overlay=x=W-w-42:y=H-h-42:eval=frame:enable='lt(mod(t,36),12)'[v1];[v1][2:v]overlay=x=W-w-42:y=H-h-42:eval=frame:enable='gte(mod(t,36),12)*lt(mod(t,36),24)'[v2];[v2][3:v]overlay=x=W-w-42:y=H-h-42:eval=frame:enable='gte(mod(t,36),24)'[vout]"

case "${VIDEO_ENCODER}" in
  h264_nvenc)
    VIDEO_ARGS=(-c:v h264_nvenc -preset p4 -tune ll -rc cbr -b:v "${VIDEO_BITRATE}" -maxrate "${VIDEO_BITRATE}" -bufsize "${BUFFER_SIZE}" -g "${GOP}" -bf 0 -pix_fmt yuv420p)
    ;;
  h264_qsv)
    VIDEO_ARGS=(-c:v h264_qsv -preset medium -b:v "${VIDEO_BITRATE}" -maxrate "${VIDEO_BITRATE}" -g "${GOP}" -bf 0 -pix_fmt nv12)
    ;;
  libx264)
    VIDEO_ARGS=(-c:v libx264 -preset veryfast -tune zerolatency -profile:v high -b:v "${VIDEO_BITRATE}" -maxrate "${VIDEO_BITRATE}" -bufsize "${BUFFER_SIZE}" -g "${GOP}" -keyint_min "${GOP}" -bf 0 -pix_fmt yuv420p)
    ;;
  *)
    echo "ERROR: VIDEO_ENCODER must be h264_nvenc, h264_qsv, or libx264." >&2
    exit 2
    ;;
esac

exec ffmpeg "${COMMON_INPUT[@]}" \
  -filter_complex "${FILTER};[vout]fps=${FPS},format=yuv420p[v]" \
  -map "[v]" -map '0:a:0?' \
  "${VIDEO_ARGS[@]}" \
  -c:a aac -b:a 160k -ar 48000 -af "aresample=async=1:first_pts=0" \
  -flvflags no_duration_filesize -f flv "${DESTINATION_RTMP_URL}"
