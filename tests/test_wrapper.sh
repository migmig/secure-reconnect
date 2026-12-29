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
expect reject "인라인 블록 \\r\\r 탈출 시도"       $'client\n<ca>\n</ca>\r\r\nplugin /tmp/evil.so\n<ca>\n</ca>'
expect reject "인라인 블록 \\f 제어문자 탈출 시도"  $'client\n<ca>\n</ca>\f\nplugin /tmp/evil.so\n<ca>\n</ca>'
expect reject "인라인 블록 내 허용되지 않은 줄"     $'<ca>\nplugin /tmp/evil.so\n</ca>'
expect reject "250바이트 초과 긴 줄(주석 분할)"     "# $(printf '%260s' '' | tr ' ' a)"
expect reject "remote 루프백(127.0.0.1)"           "remote 127.0.0.1 1194"
expect reject "remote 사설 IP(10.0.0.1)"           "remote 10.0.0.1 443"
expect reject "remote 사설 IP(192.168.1.1)"        "remote 192.168.1.1 443"
expect reject "remote 사설 IP(172.16.0.1)"         "remote 172.16.0.1 443"
expect reject "remote localhost"                   "remote localhost 443"
expect ok     "remote 공인 IP + 프로토콜"          "remote 203.0.113.10 443 tcp4-client"
expect reject "verb 과다 로깅(11)"                 "verb 11"
expect ok     "verb 허용 범위(4)"                  "verb 4"
if printf '' | bash "$W" --validate 2>/dev/null; then fail=$((fail+1)); echo "  ❌ 빈 프로필 통과"; else pass=$((pass+1)); echo "  ✅ reject  빈 프로필"; fi
# root 가 아닐 때 --up 은 거부
if bash "$W" --up 2>/dev/null; then fail=$((fail+1)); echo "  ❌ 비root --up 통과"; else pass=$((pass+1)); echo "  ✅ reject  root 아닌 --up"; fi
# tools/install.sh 의 FILES 와 sbin/secure-access-up.in 의 check_root_owned 파일 목록 일치 확인
INSTALL_SH="$(cd "$(dirname "$0")/.." && pwd)/tools/install.sh"
inst_files="$(sed -n 's/^FILES="\([^"]*\)"/\1/p' "$INSTALL_SH" | tr ' ' '\n' | sort)"
wrap_files="$(awk '/^for f in openvpn/,/; do/' "$W" | sed -e 's/^for f in //' -e 's/; do.*//' -e 's/\\//' | tr -s ' \t\n' '\n' | grep -v '^$' | sort)"
if [ "$inst_files" = "$wrap_files" ]; then
  pass=$((pass+1)); echo "  ✅ ok      install.sh 와 wrapper 의 LIBEXEC 파일 목록 일치"
else
  fail=$((fail+1)); echo "  ❌ ok      install.sh 와 wrapper 의 LIBEXEC 파일 목록 불일치"
fi
echo "wrapper: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
