# 보안 점검 및 개선 내역

[← 설치되는 것과 보안](security.md) · [← README](../README.md)

코드베이스 전체(`sbin/secure-access-up.in`, `etc/secure-access.sudoers.in`, `bin/secure-access`, `tools/*.sh`)에 대한 보안 점검 결과와 조치 내역을 기록합니다.

## 요약

| 심각도 | 항목 | 위치 | 상태 |
|---|---|---|---|
| 치명적 | `validate()` 인라인 블록 파서 불일치 (로컬 root 권한 상승) | `sbin/secure-access-up.in` | 조치 완료 (`v0.3.1`) |
| 높음 | 사용자 제어 `remote` + `pull` + root `dns-updown` 실행 및 과도한 `verb` 허용 | `sbin/secure-access-up.in` | 조치 완료 (`v0.3.1`) |
| 중간 | 연결 중 사용자 폴더에 `auth`·`profile.ovpn` 잔존 | `bin/secure-access` | 조치 완료 (`v0.3.1`) |
| 중간 | `/var/log/secure-access/openvpn.log` 전체 읽기 허용(`0644`) | `sbin/secure-access-up.in` | 조치 완료 (`v0.3.1`) |
| 중간 | `install.sh` 검증 실패 시 `$LIBEXEC` 롤백 누락 / `python.sh` 임시 폴더 미정리 | `tools/install.sh`, `tools/python.sh` | 조치 완료 (`v0.3.1`) |
| 중간 | OAuth2 SSO `state` 파라미터 미검증 | `bin/secure-access` | 서버 호환성 확인 필요 (참고) |
| 낮음 | `BASE_URL` / `SSO_HOST` 설정값 스킴·형식 미검증 | `bin/secure-access` | 조치 완료 (`v0.3.1`) |
| 낮음 | `os_password_set()`의 `shell=True` 호출 | `bin/secure-access` | 조치 완료 (`v0.3.1`) |
| 참고 | OpenVPN 관리 포트(`127.0.0.1:7501`) 무인증 / 서명 없는 Git 태그 자동 업데이트 | `sbin/secure-access-up.in`, `tools/update.sh` | 구조적 제약 (문서화) |

---

## 상세 항목 및 조치 내역

### 1. [치명적] `validate()` 인라인 블록 파서 불일치
- **문제**: `validate()`의 `awk` 스크립트는 줄 끝 `\r`을 한 번만 제거하고(`sub(/\r$/, "")`), 인라인 블록 종료를 `^[ \t]*</TAG>[ \t]*$`(스페이스·탭)로만 판정했습니다. 반면 OpenVPN의 `chomp()`는 C `isspace()`(`\r`, `\v`, `\f` 등)를 반복 제거합니다. 따라서 `</ca>\r\r` 뒤에 `plugin /tmp/evil.so` 같은 지시어를 넣으면 `awk`는 블록 내부 데이터로 무시해 통과시키지만 OpenVPN은 블록을 닫고 root 권한으로 지시어를 실행하는 우회가 가능했습니다. 또한 OpenVPN의 줄 버퍼 상한을 넘는 긴 주석 줄 분할 위험도 있었습니다.
- **조치**:
  - 모든 줄에서 제어문자(`[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]`)와 줄 중간/중복 `\r`을 거부합니다.
  - 줄 길이를 250바이트 이하로 제한합니다.
  - 인라인 블록 내부에서는 허용된 인증서·키 데이터 형식(PEM/Base64/Hex/`#` 주석/빈 줄)만 통과시키고 `<`·`>`가 들어간 비정상 줄을 거부합니다.

### 2. [높음] 사용자 제어 `remote` 및 과도한 `verb` 수준
- **문제**: `profile.ovpn`의 `remote`가 루프백(`127.0.0.1`)이나 사설 IP를 가리키면 로컬 사용자가 자신이 띄운 OpenVPN 서버로 연결시켜 `pull` 옵션과 root 권한의 `dns-updown` 실행을 유도할 수 있습니다. 또한 `verb` 수준에 상한이 없어 높은 값(7~11)으로 민감한 세션 정보가 로그에 남을 수 있었습니다.
- **조치**:
  - `remote` 호스트에서 루프백·링크로컬·사설 IP 대역(`127.*`, `10.*`, `172.16-31.*`, `192.168.*`, `169.254.*`, `0.*`)과 `localhost`/`*.local`을 차단하고, 4번째 인자(프로토콜) 형식도 검증합니다.
  - `verb` 허용 범위를 `0`~`6`으로 제한합니다.

### 3. [중간] 사용자 폴더의 `auth`·`profile.ovpn` 파일 잔존
- **문제**: `secure-access-up --up`이 두 파일을 root 전용 `/var/run/secure-access/`(0600)로 복사한 뒤에도 사용자 폴더(`~/Library/Application Support/secure-access/`)의 원본(`sha256(token)` 포함)이 세션 종료 때까지 남아 있었습니다. 감시 프로세스가 비정상 종료되면 파일이 계속 남을 수 있었습니다.
- **조치**: `cmd_up`에서 `launch()` 호출 직후(`finally`) 사용자 폴더의 `auth`와 `profile.ovpn`을 즉시 삭제합니다.

### 4. [중간] OpenVPN 로그 파일 권한 (`0644`)
- **문제**: `/var/log/secure-access/openvpn.log`가 `0644`로 생성되어 공용 Mac의 다른 로컬 사용자도 VPN 서버 IP, 터널 IP, 라우팅 정보를 읽을 수 있었습니다.
- **조치**: 로그 파일을 `0600`으로 생성한 뒤 macOS ACL(`chmod +a "user:$USER_NAME allow read"`)로 실행 사용자에게만 읽기 권한을 부여합니다(ACL 미지원 파일시스템에서만 `0644` 폴백).

### 5. [중간] 설치 실패 롤백 및 임시 디렉터리 정리
- **문제**:
  - `tools/install.sh`에서 `$LIBEXEC`로 복사 후 `codesign`/SHA-256 재검증이 실패해도 이미 복사된 파일이 root 소유로 남아 있었습니다.
  - `tools/python.sh`에서 `uv` 설치용 임시 디렉터리(`$tmp`)가 종료 시 정리되지 않았습니다.
- **조치**:
  - `install.sh`에서 복사 후 검증이 실패하면 `$LIBEXEC`을 삭제한 뒤 종료합니다.
  - `python.sh`에서 `trap`으로 임시 디렉터리를 자동 삭제합니다.

### 6. [낮음] 설정값 검증 및 `shell=True` 제거
- **문제**:
  - `~/.config/secure-access/config`의 `BASE_URL`에 `http://` 원격 주소가 들어와도 차단하지 않았고, `SSO_HOST` 형식을 검증하지 않았습니다.
  - `MacProbe.os_password_set()`가 `shell=True`로 `dscl`을 호출했습니다.
- **조치**:
  - `BASE_URL`은 `https://`(로컬 테스트용 `http://127.0.0.1`·`http://localhost` 제외)만 허용하고 `SSO_HOST`는 호스트명 형식만 허용합니다.
  - `os_password_set()`를 리스트 인자(`["/usr/bin/dscl", ".", "-authonly", user, ""]`)로 변경해 셸 실행을 제거했습니다.

---

## 구조적 제약 및 추후 검토 사항

- **OAuth2 `state` 파라미터**: 현재 공식 앱과 동일하게 `state=""`로 요청합니다. NCP SSO 서버가 임의 `state` 반환을 지원하는지 실제 환경에서 확인된 뒤 난수 `state` 검증을 추가할 수 있습니다.
- **OpenVPN 관리 포트 (`127.0.0.1:7501`)**: 서버가 내려주는 프로필이 암호 없는 `management 127.0.0.1 7501`을 요구하므로 로컬 프로세스의 연결 종료/상태 조회 가능성이 남습니다.
- **`make update` 및 `uv` 설치 스크립트**: `tools/update.sh`는 원격 저장소의 `vX.Y.Z` 태그를 신뢰하며(서명 태그 미검증), `tools/python.sh`는 Homebrew·Python이 모두 없을 때 `https://astral.sh/uv/install.sh`를 HTTPS로 받아 실행합니다.
