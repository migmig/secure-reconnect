#!/bin/bash
# tools/alias.sh — 임시 폴더에서 sudo 없이 검사
set -u
cd "$(dirname "$0")/.."; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT; pass=0; fail=0
export RC="$T/zshrc"
def(){ BIN="$T" bash tools/alias.sh --default 2>/dev/null </dev/null; }
run(){ BIN="$T" SUDO= bash tools/alias.sh "$@" >/dev/null 2>&1; }
ok(){ if [ "$2" = "$3" ]; then pass=$((pass+1)); echo "  ✅ $1"; else fail=$((fail+1)); echo "  ❌ $1 ($2 ≠ $3)"; fi; }
run vpn; ok "설치 전에는 거부" $? 1
for c in secure-access naver-vpn; do printf '#!/bin/sh\necho %s\n' $c > "$T/$c"; chmod +x "$T/$c"; done
run; ok "없으면 기본 vpn 을 만듦" "$("$T/vpn")" secure-access
rm "$T/vpn"; ln -s naver-vpn "$T/vpn"
run vpn; ok "naver-vpn 별칭을 넘겨받음" "$("$T/vpn")" secure-access
ok "naver-vpn 명령은 그대로" "$("$T/naver-vpn")" naver-vpn
run vpn; ok "다시 실행해도 성공" $? 0
echo mine > "$T/other"; run other; ok "다른 파일은 거부" "$?-$(cat "$T/other")" 1-mine
ln -s /bin/ls "$T/ll2"; run ll2; ok "다른 링크는 거부" "$?-$(readlink "$T/ll2")" 1-/bin/ls
run naver-vpn; ok "naver-vpn 이름은 거부" $? 1
run ../x; ok "경로는 거부" $? 1
rm "$T/vpn"
ok "기본 이름은 vpn (묻지 않음)" "$(def)" vpn
ok "이름을 정하기만 하고 바꾸지 않음" "$([ -e "$T/vpn" ] && echo made || echo none)" none
run --check other; ok "확인: 다른 프로그램 이름은 거부" $? 1
run --check vpn; ok "확인: 빈 이름은 통과" "$?-$([ -e "$T/vpn" ] && echo made || echo none)" 0-none
run sa; ok "다른 이름으로 설치했으면 그 이름 유지" "$(def)" sa
echo "alias vpn='x'" > "$RC"
ok "셸 alias 가 가리면 알림" "$(BIN="$T" SUDO= bash tools/alias.sh vpn | grep -c '먼저 실행')" 1
echo "alias: $pass passed, $fail failed"; [ $fail = 0 ]
