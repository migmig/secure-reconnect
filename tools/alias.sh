#!/bin/bash
# tools/alias.sh NAME — /usr/local/bin/NAME → secure-access 짧은 이름 (기본 vpn). 'make alias'·'make install' 이 호출.
#   naver-vpn 이 쓰던 별칭 링크(NAME → naver-vpn)는 넘겨받는다. naver-vpn 명령 자체와 다른 파일은 건드리지 않는다.
#   실행 중인 연결에는 영향이 없다(링크 하나만 바꿈).
set -euo pipefail
#   --default : 설치 때 쓸 이름을 표준 출력으로 (이미 만든 별칭이 있으면 그 이름, 없으면 vpn). 아무것도 바꾸지 않는다.
#   --check NAME : 쓸 수 있는 이름인지만 확인
BIN="${BIN:-/usr/local/bin}"; SUDO="${SUDO-sudo}"; RC="${RC:-$HOME/.zshrc}"
die(){ printf '❌ %s\n' "$*" >&2; exit 1; }
if [ "${1:-}" = --default ]; then
  for a in "$BIN"/*; do [ "$(readlink "$a" 2>/dev/null || true)" != secure-access ] || { basename "$a"; exit 0; }; done
  echo vpn; exit 0
fi
CHECK=; if [ "${1:-}" = --check ]; then CHECK=1; shift; fi
NAME="${1:-vpn}"
[[ "$NAME" =~ ^[a-zA-Z0-9_][a-zA-Z0-9_-]*$ ]] || die "별칭은 영문/숫자/_/- 만"
case "$NAME" in secure-access*|naver-vpn*) die "'$NAME' 은 다른 명령과 겹칩니다";; esac
[ -n "$CHECK" ] || [ -x "$BIN/secure-access" ] || die "먼저 'make install' 하세요 ($BIN/secure-access 없음)"
cur="$(readlink "$BIN/$NAME" 2>/dev/null || true)"
if [ -z "$CHECK" ] && grep -Eq "^[[:space:]]*alias[[:space:]]+${NAME}=" "$RC" 2>/dev/null; then
  echo "│  ⚠️  $RC 에 alias ${NAME}= 이 있어 그쪽이 먼저 실행됩니다 — 그 줄을 지우세요"
fi
if [ "$cur" = secure-access ]; then [ -z "$CHECK" ] || exit 0; echo "│  ✅ 별칭            $NAME → secure-access (그대로)"; exit 0; fi
if [ -e "$BIN/$NAME" ] || [ -L "$BIN/$NAME" ]; then
  [ "$cur" = naver-vpn ] || [ "$cur" = "$BIN/naver-vpn" ] || die "$BIN/$NAME 은 다른 프로그램입니다 — 바꾸지 않았습니다"
fi
[ -z "$CHECK" ] || exit 0
$SUDO ln -sfn secure-access "$BIN/$NAME"
[ "$(readlink "$BIN/$NAME")" = secure-access ] || die "별칭을 만들지 못했습니다"
echo "│  ✅ 별칭            $NAME → secure-access${cur:+ (이전: $cur)}"
