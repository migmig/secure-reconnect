#!/bin/bash
# tools/uninstall.sh — 설치물 제거 (설정 ~/.config/secure-access 는 유지). 연결 중이면 먼저 끊는다.
set -euo pipefail
BIN=/usr/local/bin; SBIN=/usr/local/sbin; LIBROOT=/usr/local/libexec/secure-access
[ "$(id -u)" != 0 ] || { echo "❌ 'make uninstall' 로 실행하세요." >&2; exit 1; }
echo "🔐 맥 관리자(sudo) 암호를 물을 수 있습니다."
[ -x "$SBIN/secure-access-up" ] && sudo "$SBIN/secure-access-up" --down || true
for a in "$BIN"/*; do
  [ -L "$a" ] && [ "$(readlink "$a")" = "secure-access" ] && sudo rm -f "$a" && echo "   별칭 제거: $a"
done
sudo rm -f "$BIN/secure-access" "$SBIN/secure-access-up" /etc/sudoers.d/secure-access
sudo rm -rf "$LIBROOT" /var/run/secure-access /var/log/secure-access
echo "✅ 제거 완료 (설정 ~/.config/secure-access 는 유지 — 완전 삭제: make purge)"
