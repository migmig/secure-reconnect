# NAVER Cloud Secure Access 터미널 연결 (`vpn`)

NAVER CLOUD Secure Access 앱을 열지 않고 터미널에서 Secure Access(ZTNA) VPN 에 연결합니다.
`naver-vpn-reconnect`(SSL VPN)와 같은 생각으로 만들었지만, Secure Access 는 로그인 방식이 달라서
**비밀번호 + 문자 OTP 대신 브라우저 SSO(NCP 로그인 + 2차 인증)** 를 씁니다.

```
vpn            # 연결: 브라우저 로그인 → 기기 정책 검사 → VPN
vpn status     # 상태 (앱으로 연결한 세션도 보여 줌)
vpn select     # 접속 대상을 다시 골라 연결
vpn down       # 터미널 세션 끊기 (앱 세션은 건드리지 않음)
vpn check      # 이 맥의 기기 정책 항목 점검 (로그인 없음)
vpn report     # 문제 신고용 진단 정보 (접속 키·아이디·주소는 가림)
```

`vpn` 은 기본으로 설치되는 이름이고, 원래 이름 `secure-access` 로도 똑같이 실행됩니다.

## 될까? — 됩니다 (앱 1.2.7 코드로 확인)

앱(`app.asar`)을 풀어 읽은 결과, 앱은 Electron 화면 + 앱에 들어 있는 OpenVPN 2.7.5 입니다.
연결 순서는 이렇습니다. 이 도구는 같은 API 를 같은 순서로 부릅니다.

| 단계 | 앱이 하는 일 | API |
|---|---|---|
| 1 | 접속 키로 테넌트 SSO 정보 조회 | `POST /accapi/api/v1/tenant/getinfo` |
| 2 | NCP SSO 로그인(OAuth2 + PKCE). 2차 인증은 NCP 로그인 화면에서 | `https://sso.gov-ncloud.com/tenants/{tid}/oauth2/authorize` → `http://127.0.0.1:12312` |
| 3 | code → 토큰 → 사용자 정보(역할·잠금 여부) | `POST …/tenant/sso/token`, `…/sso/userinfo` |
| 4 | 접속 대상 목록과 대상의 정책 | `GET /ctrapi/api/v1/access_sources`, `…/{type}/{id}/policy` |
| 5 | **기기 정책 검사(앱 안에서)**. 위반이면 서버에 실패 보고 → 연결 안 함 | `PUT …/tenant/service/failcount` |
| 6 | 접속 프로필 받기 + `push-peer-info`, `setenv UV_ZT_TARGET_*` 추가 | `GET /ctrapi/api/v1/profile` |
| 7 | 인증 파일 `접속키:아이디` / `sha256(토큰)` 을 쓰고 관리자 권한으로 openvpn 실행 | – |
| 8 | 연결 중 60초마다 정책 재검사, 세션 시간·트래픽 한도 확인, 위반이면 끊음. 끊기면 토큰 폐기 | `…/sso/revoke` |

- 서버(`kr.gov.ncloudsa.com`)는 인증 파일의 **토큰 해시**로 사용자를 확인합니다. 그래서 로그인할 때마다
  브라우저 SSO 가 필요하고(토큰은 연결이 끝나면 폐기), 비밀번호를 키체인에 둘 일이 없습니다.
- 앱의 "외부 SSO" 방식(기본 브라우저 + `127.0.0.1:12312` 로 받기)을 그대로 씁니다.

### 기기 정책은 그대로 지킵니다 (중요)

Secure Access 의 기기 정책(방화벽, 화면보호기, OS 암호, 화면 잠금, MAC 허용 목록, 앱 차단/필수,
USB·NIC, 자리비움, 접속 시간, 공인/사설 IP 변경)은 **서버가 아니라 앱 안에서** 검사합니다.
openvpn 만 띄우면 이 검사를 건너뛰게 되므로, 이 도구는 앱과 **같은 명령·같은 판정**으로 검사하고,
위반이면 앱처럼 서버에 실패를 보고한 뒤 연결하지 않습니다. 연결 중에도 감시 프로세스가 60초마다
다시 검사해 위반·허용 시간 종료·최대 세션 시간·트래픽 한도에 걸리면 끊습니다.

> ⚠️ 위반이 보고되면 앱과 똑같이 **계정이 잠기고 소명이 필요**할 수 있습니다.
> 연결 전에 `vpn check` 로 방화벽·화면보호기 등을 먼저 확인하세요.

## 처음 한 번

```bash
git clone https://github.com/migmig/secure-reconnect && cd secure-reconnect
make setup      # 지역·접속 키 (앱 설정에서 기본값을 가져옴). 비밀번호는 묻지 않음
make install    # 맥 관리자 암호 필요 — 아래 '설치되는 것' 참고. vpn 명령까지 설치됨
vpn             # 브라우저가 열리면 NCP 로그인(서브 계정이면 '서브 계정 로그인') + 2차 인증
```

접속 대상이 여럿이면 첫 연결 때 한 번 고르고, **연결된 대상은 저장돼 다음부터 묻지 않습니다**. 바꾸려면 `vpn select`.
저장된 대상이 서버 목록에서 사라지면 다시 묻습니다.

### Python 버전

Python 3.9 이상이 필요하고, `make setup`·`make install` 이 알아서 맞춥니다.

1. 지금 쓰는 `python3` 가 맞으면 그대로 씁니다.
2. 안 맞으면 이 맥에 있는 다른 Python(Homebrew, python.org, 명령줄 도구, pyenv, uv)을 찾아 씁니다.
3. 없으면 Python 3.13 을 설치합니다. `uv` 가 있으면 uv 로, 없으면 Homebrew 로 설치하고, 둘 다 없으면
   uv 를 `astral.sh` 에서 임시 폴더에 받아 설치합니다(Python 은 `~/.local/share/uv/python` 에 남음).

2·3 이면 설치된 명령만 그 Python 경로로 고정하고, 기본 `python3` 와 셸 설정은 바꾸지 않습니다.
그 Python 을 나중에 지웠다면 `make install` 을 다시 하세요. 직접 고르려면 `make install PYTHON=/경로/python3`.
`make uninstall` 은 설치한 Python 을 지우지 않습니다.

### 명령 이름

설치할 때 묻지 않고 `vpn` 으로 만듭니다(`/usr/local/bin/vpn` → `secure-access` 링크).

| 하고 싶은 것 | 명령 |
|---|---|
| 다른 이름으로 설치 | `make install ALIAS=sa` |
| 짧은 이름 없이 설치 | `make install ALIAS=-` |
| 설치 뒤 이름만 추가·연결 (VPN 은 안 끊김) | `make alias` 또는 `make alias ALIAS=sa` |

- 전에 다른 이름으로 설치했다면 다시 설치해도 그 이름을 유지합니다.
- naver-vpn 이 쓰던 `vpn` 별칭은 넘겨받고, SSL VPN 은 `naver-vpn` 으로 그대로 쓸 수 있습니다.
- `vpn` 이 다른 프로그램이면 덮어쓰지 않고 설치를 멈춥니다. 그때는 `ALIAS=` 로 다른 이름을 주세요.

연결 전에 **앱으로 연결된 세션은 앱에서 끊어 두세요**. 둘 다 관리 포트 `127.0.0.1:7501` 을 쓰므로
동시에 둘은 못 붙습니다(이 도구는 앱 세션을 절대 끊지 않고, 앱 세션이 있으면 연결을 거부합니다).

## 업데이트

받아 둔 폴더에서 한 줄이면 됩니다. 설정과 명령 이름은 그대로 유지됩니다.

```bash
make update     # 최신 릴리스를 받아 다시 설치. 맥 관리자 암호 필요
vpn --version   # 설치된 버전 (vpn status 에도 나옴)
```

- **0.1.0 을 쓰고 있다면** `make update` 가 아직 없으니 처음 한 번만 `git pull && make install` 을 하세요.
- 연결 중이거나, 폴더의 파일을 고쳤거나, `main` 브랜치가 아니면 아무것도 바꾸지 않고 멈춥니다.
- 정식 릴리스(`vX.Y.Z` 태그)만 받습니다. `main` 에만 있는 변경은 받지 않습니다.

### 릴리스 (관리자용)

1. `bin/secure-access` 의 `VERSION` 을 올린 PR 을 `main` 에 머지합니다.
2. `main` 에서 같은 번호로 릴리스를 냅니다: `gh release create v0.2.0 --target main --generate-notes`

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

## naver-vpn 과 함께 쓸 때

이름·설정 경로·sudoers 가 모두 다릅니다(`naver-vpn` ↔ `vpn`/`secure-access`). 이 도구의 `down`·연결은
naver-vpn 의 openvpn 을 끄지 않습니다. 다만 **naver-vpn 쪽 래퍼는 `pkill -f 'vpn/openvpn'` 을 쓰므로
`naver-vpn` 으로 연결하면 앱으로 연결한 Secure Access 세션이 끊깁니다** (이 도구로 연결한 세션은 안 끊김).

## 명령

| 명령 | 하는 일 |
|---|---|
| `vpn` / `vpn up [대상]` | 연결. 저장된 대상으로 바로 연결하고, 없으면 번호로 고름. 인자로 지정해도 연결되면 저장 |
| `vpn select` | 저장된 대상을 무시하고 다시 골라 연결 |
| `vpn down` | 터미널 세션 끊기(관리 포트로 pid 확인 후 SIGTERM, 안 되면 래퍼). 감시 프로세스가 토큰 폐기·파일 정리 |
| `vpn status` | 설치·설정·연결. 앱 세션이면 "앱 세션 · utun · 시각" 으로 표시 |
| `vpn check` | 방화벽·화면보호기·화면 잠금·유휴·OS·USB·NIC 를 앱과 같은 명령으로 점검(읽기 전용) |
| `vpn report` | 문제 신고용 진단 정보 출력(버전·설치·설정 상태·최근 로그). 어디에도 보내지 않음 |
| `vpn setup` | 지역·접속 키·기본 대상 |

감시 기록은 `~/.config/secure-access/watch.log` 에 남습니다(토큰은 기록하지 않음).

## 문제가 생기면

```bash
vpn report | pbcopy    # 진단 정보를 클립보드로 복사해 관리자에게 보내기
```

접속 키, 아이디, 접속 대상, IP·MAC·도메인, 맥 사용자·기기 이름, 토큰을 가립니다. openvpn 로그는 문제와 관련된 줄만 넣습니다.
정책에 걸린 앱 이름은 원인을 알 수 있게 남깁니다. 자동으로 가린 것이니 보내기 전에 한 번 훑어보세요.

## 확인된 것

- 실제로 확인됨(2026-12-23): 기본 브라우저 SSO 로그인, root 복사본 openvpn 으로 터널 연결, 연결 중 60초마다 재검사,
  `vpn down` 으로 끊기와 토큰 폐기, `vpn select` 로 다시 연결.
- 테스트로 확인됨: 앱 코드의 로그인·정책·프로필·인증 파일 형식, 서버 프로필이 허용 목록을 통과함(이 맥의 현재 프로필로 검사),
  가짜 서버로 전체 흐름 테스트, `status` 가 앱 세션을 인식함, 앱 세션이 있으면 `up`·`down` 이 손대지 않음.
- 테스트로만 확인됨: 저장된 대상으로 묻지 않고 연결(`vpn`), 정책 위반·시간·트래픽 한도로 자동 끊기.
- 앱과 다른 점: TLS 인증서를 검증합니다(앱은 검증을 끔). 연결·끊김 알림은 macOS 알림으로 보냅니다.
  화면 잠금은 잠금 이벤트 대신 현재 잠김 상태와 OS 유휴 시간으로 봅니다(앱도 이벤트를 못 받았을 때는 같음).

## 테스트

```bash
make test       # 실제 서버·SSO·openvpn·sudo 없이: 가짜 서버로 전체 흐름 + 정책 판정 + 래퍼 허용 목록
```

PR 을 올리거나 `main` 에 머지하면 GitHub 이 macOS 에서 같은 테스트를 돌립니다. 릴리스는 `main` 의 테스트가 통과한 뒤에 냅니다.

## 제거

```bash
make uninstall  # 설치물 제거(설정 유지)
make purge      # + 설정 삭제
```
