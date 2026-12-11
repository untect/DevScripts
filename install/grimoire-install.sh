#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Morgan Hickman (untect)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/hunter-read/grimoire

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Dependencies"
$STD apt install -y \
  build-essential \
  nasm \
  pkg-config \
  zlib1g-dev \
  unar \
  tesseract-ocr \
  tesseract-ocr-eng
msg_ok "Installed Dependencies"

NODE_VERSION="22" setup_nodejs
PYTHON_VERSION="3.12" setup_uv

fetch_and_deploy_gh_release "grimoire" "hunter-read/grimoire" "tarball"

msg_info "Building FFmpeg"
mkdir -p /opt/ffmpeg-src
curl_with_retry "https://ffmpeg.org/releases/ffmpeg-$(sed -n 's/^ARG FFMPEG_VERSION=//p' /opt/grimoire/Dockerfile).tar.xz" /opt/ffmpeg-src.tar.xz
echo "$(sed -n 's/^ARG FFMPEG_SHA256=//p' /opt/grimoire/Dockerfile)  /opt/ffmpeg-src.tar.xz" | $STD sha256sum -c -
tar -xJf /opt/ffmpeg-src.tar.xz -C /opt/ffmpeg-src --strip-components=1
cd /opt/ffmpeg-src
$STD ./configure \
  --disable-everything \
  --disable-autodetect \
  --disable-doc \
  --disable-network \
  --disable-debug \
  --disable-programs \
  --enable-ffmpeg \
  --enable-zlib \
  --enable-swscale \
  --enable-decoder=vp8,vp9,h264,hevc,av1,mjpeg,rawvideo \
  --enable-demuxer=matroska,mov \
  --enable-parser=vp8,vp9,h264,hevc,av1,mjpeg \
  --enable-muxer=image2,image2pipe \
  --enable-encoder=png,mjpeg \
  --enable-protocol=file,pipe \
  --enable-filter=scale,null
$STD make -j"$(nproc)"
strip ffmpeg
install -m 0755 ffmpeg /usr/local/bin/ffmpeg
rm -rf /opt/ffmpeg-src /opt/ffmpeg-src.tar.xz
msg_ok "Built FFmpeg"

msg_info "Building Grimoire Frontend"
cd /opt/grimoire/frontend
$STD npm ci
$STD npm run build
rm -rf /opt/grimoire/frontend/node_modules
msg_ok "Built Grimoire Frontend"

msg_info "Installing Grimoire Backend"
cd /opt/grimoire
$STD uv venv --python 3.12 /opt/grimoire/.venv
# PyMuPDF without its unused ONNX layout-analysis deps, as the upstream Dockerfile does
$STD uv pip install --python /opt/grimoire/.venv/bin/python -r <(grep -v '^pymupdf==' backend/requirements.txt)
$STD uv pip install --python /opt/grimoire/.venv/bin/python --no-deps "$(grep '^pymupdf==' backend/requirements.txt)"
msg_ok "Installed Grimoire Backend"

msg_info "Configuring Grimoire"
mkdir -p /opt/grimoire_data /opt/grimoire_library/{books,armory,maps,tokens,audio,models}
cat <<EOF >/opt/grimoire/.env
LIBRARY_PATH=/opt/grimoire_library
DATA_PATH=/opt/grimoire_data
BASE_URL=http://${LOCAL_IP}:9481
WORKERS=1
PYTHONUNBUFFERED=1
MALLOC_ARENA_MAX=2
EOF
chmod 600 /opt/grimoire/.env
msg_ok "Configured Grimoire"

msg_info "Creating Service"
cat <<EOF >/etc/systemd/system/grimoire.service
[Unit]
Description=Grimoire TTRPG Library
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
WorkingDirectory=/opt/grimoire
EnvironmentFile=/opt/grimoire/.env
ExecStart=/opt/grimoire/.venv/bin/python -m uvicorn backend.main:app --host 0.0.0.0 --port 9481 --workers 1
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now grimoire
msg_ok "Created Service"

motd_ssh
customize
cleanup_lxc
