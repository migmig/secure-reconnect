# Secure Access 터미널 연결 (`vpn`)

NAVER CLOUD **Secure Access** 앱을 열지 않고 맥 터미널에서 VPN 에 연결합니다.
`vpn` 을 치고 브라우저에서 NCP 로그인과 2차 인증을 마치면 연결됩니다.

```bash
vpn            # 연결
vpn status     # 상태 보기
vpn down       # 끊기
```

## 처음 한 번

Secure Access 앱이 설치된 맥에서 실행하세요. Python 은 3.9 이상이면서 TLS 1.3 을 지원해야 하며(macOS 기본 python3 는 해당 없음), 없으면 알아서 설치합니다.

```bash
git clone https://github.com/migmig/secure-reconnect && cd secure-reconnect
make setup      # 지역·접속 키 입력 (앱 설정에서 기본값을 가져옴)
make install    # 설치 (맥 관리자 암호 필요)
vpn check       # 기기 정책에 걸리는 것이 없는지 점검
vpn             # 연결 (서브 계정이면 브라우저에서 '서브 계정 로그인')
```

접속 대상이 여럿이면 처음에 한 번만 고르면 됩니다. 다음부터는 저장된 대상으로 바로 연결합니다.
개인에서 그룹으로 바꾸려면 `vpn down` 뒤 `vpn select` 를 실행하세요.

네트워크 문제 등으로 끊기면 알림과 함께 로그인 화면이 열리고, 로그인하면 다시 연결됩니다. ([자세히](docs/reconnect.md))

> [!WARNING]
> 방화벽, 화면보호기 같은 기기 정책을 위반한 채 연결하면 앱과 똑같이 서버에 보고되어
> **계정이 잠기고 소명이 필요**할 수 있습니다. 연결 전에 `vpn check` 로 먼저 확인하세요.

## 명령

| 명령 | 하는 일 |
|---|---|
| `vpn` | 저장된 대상으로 연결 |
| `vpn up <대상>` | 대상을 지정해 연결하고 저장 |
| `vpn up --limit <분>` | 연결하고 지정한 시간(1~1440분)이 지나면 자동으로 끊기 |
| `vpn select` | 대상(개인/그룹)을 다시 골라 연결. 연결 중이면 먼저 `vpn down` |
| `vpn down` | 끊기 (앱으로 연결한 세션은 건드리지 않음) |
| `vpn status` | 설치·설정·연결 상태 (앱 세션·남은 시간·트래픽도 표시) |
| `vpn logs` | 최근 감시 기록·openvpn 로그 보기 (`watch` / `openvpn`, `-n`, `-f`) |
| `vpn check` | 이 맥의 기기 정책 항목 점검 (로그인 없음) |
| `vpn report` | 문제 신고용 진단 정보 출력 (버전·설치·설정 상태·최근 로그). 어디에도 보내지 않음 |
| `vpn setup` | 지역·접속 키·기본 대상·자동 재연결 설정 |
| `vpn --version` | 설치된 버전 |

`secure-access` 라는 이름으로도 똑같이 실행됩니다.

## 업데이트

`vpn down` 으로 끊은 뒤, 받아 둔 폴더에서 실행하세요. 설정과 명령 이름은 유지됩니다.

```bash
make update     # 최신 릴리스로 업데이트 (맥 관리자 암호 필요)
```

0.1.0 을 쓰고 있다면 `make update` 가 없으니 처음 한 번만 `git pull && make install` 을 하세요.

## 문제가 생기면

| 상황 | 해결 |
|---|---|
| 앱으로 이미 연결돼 있어 연결이 거부됨 | 앱에서 끊고 다시 `vpn` (둘을 동시에 쓸 수 없음) |
| Secure Access 앱을 업데이트함 | `make install` 다시 실행 |
| 설치 때 쓴 Python 을 지움 | `make install` 다시 실행 |
| `tlsv1 alert protocol version` / TLS 1.3 미지원 안내 | 기본 python3 가 LibreSSL 판. `make install` 로 TLS 1.3 되는 Python 으로 다시 설치 |
| `vpn` 이라는 다른 프로그램이 있어 설치가 멈춤 | `make install ALIAS=sa` 처럼 다른 이름으로 설치 |
| 대상 목록에 그룹이 없음 | 목록은 서버가 계정 권한에 따라 줍니다. 관리자에게 그룹 권한을 요청하세요 |
| `make update` 가 멈춤 | 연결 중이거나, 폴더의 파일을 고쳤거나, `main` 브랜치가 아닌 경우입니다. 화면의 안내를 따르세요 |

그래도 안 되면 진단 정보를 복사해 관리자에게 보내세요.

```bash
vpn report | pbcopy    # 진단 정보를 클립보드로 복사
```

접속 키, 아이디, 접속 대상, IP·MAC·도메인, 맥 사용자·기기 이름, 토큰은 자동으로 가립니다. openvpn 로그는 문제와 관련된 줄만 넣고,
정책에 걸린 앱 이름은 원인을 알 수 있게 남깁니다. 보내기 전에 한 번 훑어보세요.

로그를 직접 보려면 다음 파일을 여세요.

- 연결: `/var/log/secure-access/openvpn.log`
- 연결 중 정책 검사: `~/.config/secure-access/watch.log`

## 제거

```bash
make uninstall  # 제거 (설정은 유지)
make purge      # 설정까지 삭제
```

## 더 알아보기

- [설치 옵션](docs/install-options.md): 명령 이름 바꾸기, Python 고르기, naver-vpn 과 함께 쓰기
- [끊겼을 때 다시 연결하기](docs/reconnect.md): 다시 연결하는 조건, 취소하고 끄는 법, 자동 끊기 확인
- [동작 방식](docs/how-it-works.md): 연결 순서, 기기 정책 검사, 실제로 확인된 범위
- [설치되는 것과 보안](docs/security.md): 설치 경로, root 래퍼의 안전장치 ([보안 점검 내역](docs/security-review.md))
- [개발·릴리스](docs/development.md): 테스트, 릴리스 내는 방법 ([개선점 분석](docs/improvements.md))
