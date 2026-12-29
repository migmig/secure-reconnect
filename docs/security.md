# 설치되는 것과 root 래퍼

[← README](../README.md)

## 설치되는 것

| 경로 | 내용 |
|---|---|
| `/usr/local/bin/secure-access` | 클라이언트 (Python 3.9 이상, 표준 라이브러리만) |
| `/usr/local/bin/vpn` | `secure-access` 링크 (기본 명령 이름) |
| `/usr/local/libexec/secure-access/bin/` | 앱의 `vpn/` 폴더(openvpn·dns-updown·암호 모듈) **root 소유 복사본** |
| `/usr/local/sbin/secure-access-up` | root 래퍼 |
| `/etc/sudoers.d/secure-access` | 래퍼를 `--up` / `--down` / `--cleanup` 인자로만 암호 없이 |
| `~/.config/secure-access/config` | 지역·접속 키·기본 대상 (0600) |
| `~/Library/Application Support/secure-access/` | 연결 중에만 있는 프로필·인증 파일 (폴더 0700, 파일 0600) |
| `/var/log/secure-access/openvpn.log` | openvpn 로그 (읽기 가능) |

앱이 업데이트되면 `make install` 을 다시 하세요(`vpn status` 가 복사본이 앱과 다르면 알려 줍니다).

## root 래퍼는 어떻게 안전한가

NOPASSWD 래퍼가 임의 설정·스크립트를 root 로 돌리면 곧 root 셸이 됩니다. 그래서:

1. **앱 번들의 openvpn 을 root 로 돌리지 않습니다.** `/Applications/…` 의 앱 파일은 사용자 소유라
   사용자 권한으로 바꿀 수 있습니다. 설치 때 앱 서명(Team ID `RX8JGWX6RU`)을 확인하고, root 소유 폴더로
   복사한 뒤 복사본의 서명·해시를 다시 확인합니다. 래퍼는 실행 전마다 복사본과 그 위 폴더 전부가
   root 소유이고 그룹/기타 쓰기 불가인지 확인합니다.
2. **경로를 인자로 받지 않습니다.** 래퍼는 고정 경로만 쓰고, sudoers 는 세 가지 인자만 허용합니다.
3. **사용자 파일은 사용자 권한으로 읽습니다.** 프로필·인증 파일을 `sudo -u 사용자 cat` 으로 읽어
   root 전용 폴더(`/var/run/secure-access`, 0600)에 복사하고 그 복사본으로 검사·실행합니다.
   심볼릭 링크로 root 파일을 가리켜도 읽히지 않고, 검사 뒤 바꿔치기도 안 됩니다.
4. **프로필은 허용 목록으로 검사합니다.** 지금 서버가 주는 프로필의 지시어만 허용하고
   `up/down/script-security/plugin/config/log/status/writepid/cd/tls-verify…` 와 파일 경로를 받는 형태
   (`auth-user-pass <파일>`, `management … <암호파일>`, `ca <파일>` 등), `setenv` 의 다른 변수는 모두 거부합니다.
   스크립트는 래퍼가 붙이는 root 소유 `dns-updown`(앱과 같은 DNS 처리)만 돕니다.
   서버 프로필에 새 지시어가 생겨 거부되면 `sbin/secure-access-up.in` 의 목록을 검토해 추가하세요.
5. **자기 openvpn 만 끕니다.** `--down` 은 pid 파일의 프로세스가 복사본 경로로 실행된 openvpn 일 때만
   종료합니다(앱·naver-vpn 의 openvpn 은 건드리지 않음). 복사본 경로에는 `vpn/openvpn` 이 들어가지 않아
   naver-vpn 의 `pkill -f vpn/openvpn` 에도 걸리지 않습니다.

자세한 보안 점검 결과와 개선 내역은 [보안 점검 및 개선 내역](security-review.md)을 참고하세요.
