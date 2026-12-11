#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: Morgan Hickman (untect)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/hunter-read/grimoire

APP="Grimoire"
var_tags="${var_tags:-ttrpg;library;pdf}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-2048}"
var_disk="${var_disk:-8}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
#var_arm64="${var_arm64:-no}" # unset = ask the user; set yes/no only when verified
var_unprivileged="${var_unprivileged:-1}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -d /opt/grimoire ]]; then
    msg_error "No ${APP} Installation Found!"
    exit
  fi

  if check_for_gh_release "grimoire" "hunter-read/grimoire"; then
    msg_info "Stopping Grimoire"
    systemctl stop grimoire
    msg_ok "Stopped Grimoire"

    create_backup /opt/grimoire/.env

    CLEAN_INSTALL=1 fetch_and_deploy_gh_release "grimoire" "hunter-read/grimoire" "tarball"

    restore_backup

    if [[ "$(/usr/local/bin/ffmpeg -version 2>/dev/null | awk 'NR==1{print $3}')" != "$(sed -n 's/^ARG FFMPEG_VERSION=//p' /opt/grimoire/Dockerfile)" ]]; then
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
    fi

    msg_info "Building Grimoire Frontend"
    cd /opt/grimoire/frontend
    $STD npm ci
    $STD npm run build
    rm -rf /opt/grimoire/frontend/node_modules
    msg_ok "Built Grimoire Frontend"

    msg_info "Installing Grimoire Backend"
    cd /opt/grimoire
    $STD uv venv --python 3.12 /opt/grimoire/.venv
    $STD uv pip install --python /opt/grimoire/.venv/bin/python -r <(grep -v '^pymupdf==' backend/requirements.txt)
    $STD uv pip install --python /opt/grimoire/.venv/bin/python --no-deps "$(grep '^pymupdf==' backend/requirements.txt)"
    msg_ok "Installed Grimoire Backend"

    msg_info "Starting Grimoire"
    systemctl start grimoire
    msg_ok "Started Grimoire"
    msg_ok "Updated successfully!"
  fi
  exit
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}${APP} setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}Access it using the following URL:${CL}"
echo -e "${GATEWAY}${BGN}http://${IP}:9481${CL}"
