#!/bin/bash
# root 래퍼의 프로필 허용 목록 검사(--validate, root 불필요) 테스트
set -u
W="$(cd "$(dirname "$0")/.." && pwd)/sbin/secure-access-up.in"
pass=0; fail=0
BASE='client
dev tun
proto tcp4-client
remote vpn.example.com 443
auth-user-pass
auth-nocache
management 127.0.0.1 7501
pull-filter ignore "peer-id"
verb 4       # ( comment )
<ca>
-----BEGIN CERTIFICATE-----
AAAA
-----END CERTIFICATE-----
</ca>
push-peer-info
setenv UV_ZT_TARGET_TYPE account
setenv UV_ZT_TARGET_ID acc-123'
expect(){ # expect <ok|reject> <설명> <추가 줄>
  local want="$1" name="$2" extra="$3" got
  if printf '%s\n%s\n' "$BASE" "$extra" | bash "$W" --validate 2>/dev/null; then got=ok; else got=reject; fi
  if [ "$got" = "$want" ]; then pass=$((pass+1)); printf '  ✅ %-7s %s\n' "$want" "$name"
  else fail=$((fail+1)); printf '  ❌ %-7s %s (got %s)\n' "$want" "$name" "$got"; fi
}
echo "wrapper --validate:"
expect ok     "실제 프로필과 같은 구성"           ""
expect reject "up 스크립트"                        "up /tmp/x.sh"
expect reject "script-security"                    "script-security 2"
expect reject "plugin"                             "plugin /tmp/x.so"
expect reject "다른 config 포함"                   "config /etc/x"
expect reject "status 파일 쓰기(root 파일 덮어쓰기)" "status /etc/sudoers"
expect reject "log 파일 쓰기"                      "log /etc/sudoers"
expect reject "writepid"                           "writepid /etc/sudoers"
expect reject "cd"                                 "cd /tmp"
expect reject "auth-user-pass 파일 지정"           "auth-user-pass /var/root/secret"
expect reject "management 암호 파일"               "management 127.0.0.1 7501 /etc/master.passwd"
expect reject "management 외부 주소"               "management 0.0.0.0 7501"
expect reject "setenv 다른 변수"                   "setenv PATH /tmp"
expect reject "setenv 값에 \$"                     'setenv UV_ZT_TARGET_ID $(id)'
expect reject "tls-verify"                         "tls-verify /tmp/x"
expect reject "ca 파일 경로"                       "ca /var/root/key.pem"
expect reject "<connection> 블록"                  $'<connection>\nremote a 1\n</connection>'
expect reject "dev tap"                            "dev tap"
expect reject "-- 붙인 금지 지시어"                "--up /tmp/x"
expect reject "닫히지 않은 블록"                   "<tls-crypt>"
expect ok     "인라인 tls-crypt"                   $'<tls-crypt>\nxx\n</tls-crypt>'
if printf '' | bash "$W" --validate 2>/dev/null; then fail=$((fail+1)); echo "  ❌ 빈 프로필 통과"; else pass=$((pass+1)); echo "  ✅ reject  빈 프로필"; fi
# root 가 아닐 때 --up 은 거부
if bash "$W" --up 2>/dev/null; then fail=$((fail+1)); echo "  ❌ 비root --up 통과"; else pass=$((pass+1)); echo "  ✅ reject  root 아닌 --up"; fi
echo "wrapper: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
