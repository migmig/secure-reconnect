#!/bin/bash
# tools/update.sh — 'make update'. main 을 최신 릴리스 태그(vX.Y.Z)까지 빨리감기한 뒤 다시 설치한다.
#   릴리스로 내지 않은 main 의 변경은 받지 않는다. 고친 파일이 있거나 연결 중이면 아무것도 바꾸지 않고 멈춘다.
#   설정(~/.config/secure-access)과 명령 이름은 그대로 둔다.
set -euo pipefail
cd "$(dirname "$0")/.."
BIN="${BIN:-/usr/local/bin}"; INSTALL="${INSTALL:-tools/install.sh}"; PS="${PS:-ps}"   # 테스트용
say(){ printf '│  %s\n' "$*"; }
die(){ printf '❌ %s\n' "$*" >&2; exit 1; }

# git 이 실행 중인 이 파일을 바꿔도 되도록 전부 읽은 뒤 실행한다
main(){
  local latest installed target alias_name="" a
  [ "$(id -u)" != 0 ] || [ -n "${ALLOW_ROOT:-}" ] || die "'sudo make update' 말고 'make update' 로 실행하세요."
  [ -e .git ] || die "git 으로 받은 폴더가 아닙니다 — README 의 '처음 한 번' 대로 git clone 한 뒤 설치하세요 (설정은 유지됩니다)."
  [ "$(git symbolic-ref --short -q HEAD || true)" = main ] || die "main 브랜치가 아닙니다 — 'git switch main' 뒤 다시 하세요."
  [ -z "$(git status --porcelain --untracked-files=no)" ] || die "고친 파일이 있어 멈췄습니다 — 'git status' 로 확인하세요."
  if "$PS" -axwwo command= | grep '^/usr/local/libexec/secure-access/bin/openvpn' >/dev/null; then   # -q 는 pipefail 과 겹치면 놓칠 수 있다
    die "연결 중입니다 — 'vpn down' 으로 끊은 뒤 다시 하세요."
  fi

  printf '\n╭─ 🚀 Secure Access 업데이트 ──────────────\n'
  git fetch --quiet --tags origin main || die "GitHub 에서 받지 못했습니다 — 네트워크를 확인하세요."
  latest="$(git tag -l 'v*' --sort=v:refname | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | tail -n 1 || true)"
  [ -n "$latest" ] || die "아직 릴리스가 없습니다."
  if ! git merge-base --is-ancestor "$latest" HEAD; then
    git --no-pager log --no-merges --format='│    · %s' "HEAD..$latest"
    git merge --quiet --ff-only "$latest" >/dev/null || die "$latest 로 빨리감기할 수 없습니다 — main 에 따로 만든 커밋이 있습니다."
  fi

  target="$(sed -n 's/^VERSION = "\(.*\)".*/\1/p' bin/secure-access)"
  installed="$("$BIN/secure-access" --version 2>/dev/null | awk '{print $2}' || true)"
  say "설치됨 ${installed:-없음} → 최신 $target"
  if [ "$installed" = "$target" ]; then
    local app_ovpn="/Applications/NAVER Cloud Secure Access.app/Contents/Resources/vpn/openvpn"
    local lib_ovpn="/usr/local/libexec/secure-access/bin/openvpn"
    if [ -f "$app_ovpn" ] && [ -f "$lib_ovpn" ] && \
       [ "$(shasum -a 256 < "$app_ovpn")" != "$(shasum -a 256 < "$lib_ovpn")" ]; then
      say "⚠️  Secure Access 앱이 업데이트되어 openvpn 복사본이 다릅니다 — 'make install' 을 다시 실행하세요"
    fi
    printf '╰─ ✅ 이미 최신입니다 (앱을 업데이트했다면 make install)\n\n'
    return 0
  fi
  # 짧은 이름 없이(ALIAS=-) 쓰던 설치에는 vpn 을 새로 만들지 않는다
  if [ -n "$installed" ]; then
    alias_name=-
    for a in "$BIN"/*; do [ "$(readlink "$a" 2>/dev/null || true)" != secure-access ] || alias_name=""; done
  fi
  ALIAS="$alias_name" bash "$INSTALL"
}
main "$@"; exit
