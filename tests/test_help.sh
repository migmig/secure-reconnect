#!/bin/bash
# make 도움말 — 모든 명령이 나오는지, 터미널이 아닐 때 색 코드가 섞이지 않는지
set -u
cd "$(dirname "$0")/.."; pass=0; fail=0
ok(){ if [ "$2" = "$3" ]; then pass=$((pass+1)); echo "  ✅ $1"; else fail=$((fail+1)); echo "  ❌ $1 ($2 ≠ $3)"; fi; }
unset FORCE_COLOR NO_COLOR
out="$(bash tools/help.sh)"
missing=; for t in $(sed -n 's/^\.PHONY: //p' Makefile); do grep -q "make $t " <<<"$out" || missing="$missing $t"; done
ok "모든 명령에 설명이 있음" "$missing" ""
ok "터미널이 아니면 색 없음" "$(grep -c $'\033' <<<"$out")" 0
ok "색을 켜면 색이 나옴" "$(FORCE_COLOR=1 bash tools/help.sh | grep -c $'\033\[32mmake update')" 1
ok "NO_COLOR 면 색 없음" "$(FORCE_COLOR=1 NO_COLOR=1 bash tools/help.sh | grep -c $'\033')" 0
echo "help: $pass passed, $fail failed"; [ $fail = 0 ]
