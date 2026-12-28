#!/bin/bash
# tools/help.sh MAKEFILE — 'make' / 'make help'. Makefile 의 '##@ 묶음' 과 '명령: ## 이모지 설명' 을 읽어 보여 준다.
set -euo pipefail
cd "$(dirname "$0")/.."
b= d= c= g= y= r=
if { [ -t 1 ] || [ -n "${FORCE_COLOR:-}" ]; } && [ -z "${NO_COLOR:-}" ]; then
  b=$'\033[1m' d=$'\033[2m' c=$'\033[36m' g=$'\033[32m' y=$'\033[33m' r=$'\033[0m'
fi
ver="$(sed -n 's/^VERSION = "\(.*\)".*/\1/p' bin/secure-access)"
printf '\n%s╭─%s %s🛡  NAVER Cloud Secure Access 터미널 연결%s %sv%s%s\n' "$d" "$r" "$b$c" "$r" "$d" "$ver" "$r"
awk -v b="$b" -v d="$d" -v c="$c" -v g="$g" -v y="$y" -v r="$r" '
  /^##@ / { printf "%s│%s\n%s│%s  %s%s%s\n", d, r, d, r, b y, substr($0, 5), r; next }
  /^[a-z][a-z-]*:.*## / {
    name = $0; sub(/:.*/, "", name)
    text = $0; sub(/^.*## /, "", text)
    icon = text; sub(/ .*/, "", icon); sub(/^[^ ]* /, "", text)
    sudo = sub(/ \[sudo\]$/, "", text) ? "  " y "[sudo]" r : ""
    printf "%s│%s    %s  %smake %-10s%s %s%s\n", d, r, icon, g, name, r, text, sudo
  }' "${1:-Makefile}"
printf '%s│%s\n%s╰─%s %s[sudo]%s 는 맥 관리자 암호를 물을 수 있습니다\n\n' "$d" "$r" "$d" "$r" "$y" "$r"
