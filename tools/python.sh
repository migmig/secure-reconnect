#!/bin/bash
# tools/python.sh — 이 도구에 맞는 Python(3.9 이상, TLS 1.3 지원 ssl 포함)을 찾고, 없으면 설치한다. 'make setup'·'make install' 이 호출.
#   (인자 없음) : 찾거나 설치해서 경로를 표준 출력으로 (안내문은 표준 오류로)
#   --find      : 찾기만 한다. 없으면 실패
#   --shebang   : 찾거나 설치해서, 설치할 클라이언트의 첫 줄(#! 뒤)에 쓸 값을 출력
# 기존 Python 과 셸 설정은 바꾸지 않는다. PYTHON=/경로/python3 로 직접 지정할 수 있다.
set -euo pipefail
MIN_MINOR=9                       # 3.9 = macOS 명령줄 도구의 python3. 테스트한 가장 낮은 버전
INSTALL_VER=3.13                  # 맞는 Python 이 없을 때 설치할 버전
DIRS="${PY_DIRS-/opt/homebrew/bin /usr/local/bin /Library/Frameworks/Python.framework/Versions/Current/bin /usr/bin}"
UV_URL=https://astral.sh/uv/install.sh
UV_TMP=""
trap 'rm -rf "${UV_TMP:-}"' EXIT

note(){ printf '│  %s\n' "$*" >&2; }
die(){ printf '❌ %s\n' "$*" >&2; exit 1; }

# 가상환경은 나중에 없어지면 명령이 깨지므로 쓰지 않는다.
usable(){
  [ -x "$1" ] || return 1
  # 명령줄 도구가 없으면 /usr/bin/python3 는 설치 창만 띄우는 껍데기다
  if [ "$1" = /usr/bin/python3 ]; then xcode-select -p >/dev/null 2>&1 || return 1; fi
  # 관리 서버는 TLS 1.3 만 받는다. macOS 기본 python3 는 LibreSSL 2.8 이라 TLS 1.3 이 없어 접속이 거부된다
  "$1" -c "import sys, ssl
sys.exit(not (sys.version_info[0] == 3 and sys.version_info[1] >= $MIN_MINOR and sys.prefix == sys.base_prefix and ssl.HAS_TLSv1_3))" >/dev/null 2>&1 </dev/null
}
uv_find(){ "$1" python find --no-project --managed-python "$INSTALL_VER" 2>/dev/null; }

find_python(){
  local p d
  p="$(command -v python3 || true)"
  if usable "$p"; then echo "$p"; return; fi
  for d in $DIRS "$HOME"/.pyenv/versions/*/bin; do
    for p in "$d/python3" "$d"/python3.[0-9]*; do
      case "$p" in *-config) continue;; esac
      if usable "$p"; then echo "$p"; return; fi
    done
  done
  if command -v uv >/dev/null && p="$(uv_find uv)" && usable "$p"; then echo "$p"; return; fi
  return 1
}

install_python(){
  local uv=uv p tmp
  note "맞는 Python(3.$MIN_MINOR 이상, TLS 1.3 지원)이 없어 Python $INSTALL_VER 을 설치합니다"
  if ! command -v uv >/dev/null; then
    if command -v brew >/dev/null; then
      brew install "python@$INSTALL_VER" >&2 || die "Homebrew 로 Python 을 설치하지 못했습니다"
      p="$(brew --prefix "python@$INSTALL_VER")/bin/python$INSTALL_VER"
      usable "$p" || die "설치한 Python 을 쓸 수 없습니다: $p"
      echo "$p"; return
    fi
    # uv 는 임시 폴더에만 받는다 (PATH·셸 설정은 그대로, 종료 시 자동 정리)
    UV_TMP="$(mktemp -d "${TMPDIR:-/tmp}/secure-access-uv.XXXXXX")"
    tmp="$UV_TMP"
    note "uv 를 임시 폴더에 받습니다 ($UV_URL)"
    curl --proto '=https' --tlsv1.2 -fsSL "$UV_URL" -o "$tmp/install.sh" || die "uv 를 받지 못했습니다 — 네트워크를 확인하세요"
    UV_UNMANAGED_INSTALL="$tmp/bin" sh "$tmp/install.sh" >&2 || die "uv 를 준비하지 못했습니다"
    uv="$tmp/bin/uv"
  fi
  "$uv" python install --no-bin "$INSTALL_VER" >&2 || die "uv 로 Python 을 설치하지 못했습니다"
  p="$(uv_find "$uv")" || die "설치한 Python 을 찾지 못했습니다"
  usable "$p" || die "설치한 Python 을 쓸 수 없습니다: $p"
  echo "$p"
}

mode="${1:-}"
case "$mode" in ""|--find|--shebang) ;; *) die "모르는 인자: $mode";; esac
if [ -n "${PYTHON:-}" ]; then
  py="$(command -v "$PYTHON" || true)"
  usable "$py" || die "PYTHON=$PYTHON 은 쓸 수 없습니다 (Python 3.$MIN_MINOR 이상, TLS 1.3 지원 ssl 포함, 가상환경 아님)"
  echo "$py"; exit 0
fi
if ! py="$(find_python)"; then
  [ "$mode" != --find ] || die "맞는 Python(3.$MIN_MINOR 이상, TLS 1.3 지원)이 없습니다 — 'make install' 이 설치해 줍니다"
  py="$(install_python)"
fi
# 평소 쓰는 python3 가 맞으면 그대로 따라가고(업그레이드해도 안 깨짐), 아니면 찾은 경로로 고정한다
if [ "$mode" = --shebang ] && [ "$py" = "$(command -v python3 || true)" ]; then py="/usr/bin/env python3"; fi
echo "$py"
