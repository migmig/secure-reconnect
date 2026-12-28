# 설치 옵션

[← README](../README.md)

## Python 버전

Python 3.9 이상이고 **TLS 1.3 을 지원하는 OpenSSL 판**이어야 하며(관리 서버가 TLS 1.3 만 받습니다.
macOS 기본 `/usr/bin/python3` 는 LibreSSL 2.8 이라 안 됩니다), `make setup`·`make install` 이 알아서 맞춥니다.

1. 지금 쓰는 `python3` 가 맞으면 그대로 씁니다.
2. 안 맞으면 이 맥에 있는 다른 Python(Homebrew, python.org, 명령줄 도구, pyenv, uv)을 찾아 씁니다.
3. 없으면 Python 3.13 을 설치합니다. `uv` 가 있으면 uv 로, 없으면 Homebrew 로 설치하고, 둘 다 없으면
   uv 를 `astral.sh` 에서 임시 폴더에 받아 설치합니다(Python 은 `~/.local/share/uv/python` 에 남음).

2·3 이면 설치된 명령만 그 Python 경로로 고정하고, 기본 `python3` 와 셸 설정은 바꾸지 않습니다.
그 Python 을 나중에 지웠다면 `make install` 을 다시 하세요. 직접 고르려면 `make install PYTHON=/경로/python3`.
`make uninstall` 은 설치한 Python 을 지우지 않습니다.

## 명령 이름

설치할 때 묻지 않고 `vpn` 으로 만듭니다(`/usr/local/bin/vpn` → `secure-access` 링크).

| 하고 싶은 것 | 명령 |
|---|---|
| 다른 이름으로 설치 | `make install ALIAS=sa` |
| 짧은 이름 없이 설치 | `make install ALIAS=-` |
| 설치 뒤 이름만 추가·연결 (VPN 은 안 끊김) | `make alias` 또는 `make alias ALIAS=sa` |

- 전에 다른 이름으로 설치했다면 다시 설치해도 그 이름을 유지합니다.
- naver-vpn 이 쓰던 `vpn` 별칭은 넘겨받고, SSL VPN 은 `naver-vpn` 으로 그대로 쓸 수 있습니다.
- `vpn` 이 다른 프로그램이면 덮어쓰지 않고 설치를 멈춥니다. 그때는 `ALIAS=` 로 다른 이름을 주세요.

## naver-vpn 과 함께 쓸 때

이름·설정 경로·sudoers 가 모두 다릅니다(`naver-vpn` ↔ `vpn`/`secure-access`). 이 도구의 `down`·연결은
naver-vpn 의 openvpn 을 끄지 않습니다. 다만 **naver-vpn 쪽 래퍼는 `pkill -f 'vpn/openvpn'` 을 쓰므로
`naver-vpn` 으로 연결하면 앱으로 연결한 Secure Access 세션이 끊깁니다** (이 도구로 연결한 세션은 안 끊김).
