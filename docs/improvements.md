# 개선점 분석 및 진행 내역

[← 개발·릴리스](development.md) · [← README](../README.md)

보안 점검([security-review.md](security-review.md)) 이후 코드베이스 전반의 기능 신뢰성, 운영성, 사용자 경험(UX), 테스트·CI 관점에서 도출한 개선 항목과 조치 내역을 정리합니다.

## 요약

| 단계 | 우선순위 | 항목 | 위치 | 상태 |
|---|---|---|---|---|
| 1단계 | 높음 | `notify()` 한글 알림 `osascript` 문법 오류(-2741) 수정 | `bin/secure-access` | 완료 (`v0.3.1`) |
| 1단계 | 높음 | `vpn down` → 즉시 재연결 시 `_watch` 경합 및 `SIGTERM` 미처리 수정 | `bin/secure-access` | 완료 (`v0.3.1`) |
| 1단계 | 높음 | `auth` 즉시 삭제 이후 `vpn report` `user_id` 가림 보완 | `bin/secure-access` | 완료 (`v0.3.1`) |
| 1단계 | 중간 | `open()` 미닫힘(`ResourceWarning`) 및 `vpn status` TOCTOU 크래시 수정 | `bin/secure-access` | 완료 (`v0.3.1`) |
| 1단계 | 중간 | 테스트 임시 폴더(`/tmp/sa-test-*`, `test_python.sh`) 미정리 및 `-W error` 적용 | `tests/`, `Makefile` | 완료 (`v0.3.1`) |
| 2단계 | 중간 | `watch.log` 크기 제한·로테이션 및 `0600` 권한 강제 | `bin/secure-access` | 완료 (`v0.3.1`) |
| 2단계 | 중간 | `vpn status`에 남은 세션 시간·트래픽 사용량/한도 표시 | `bin/secure-access` | 완료 (`v0.3.1`) |
| 2단계 | 중간 | `vpn logs` 하위 명령 추가 (`-f`, `-n`, `watch`/`openvpn`) | `bin/secure-access`, `README.md` | 완료 (`v0.3.1`) |
| 2단계 | 중간 | `vpn check` 항목별 조치 가이드 보강 | `bin/secure-access` | 완료 (`v0.3.1`) |
| 2단계 | 낮음 | `vpn setup`에서 `RECONNECT` 설정 지원 | `bin/secure-access` | 완료 (`v0.3.1`) |
| 2단계 | 낮음 | `sbin/secure-access-up.in` 파일 검사 목록 동기화 (`MagicCryptoV22.dll.lic`) | `sbin/secure-access-up.in`, `tests/test_wrapper.sh` | 완료 (`v0.3.1`) |
| 2단계 | 낮음 | `uninstall.sh` 잔여 `_watch`/`_reconnect` 정리 및 `update.sh` 앱 변경 감지 | `tools/uninstall.sh`, `tools/update.sh` | 완료 (`v0.3.1`) |
| 추후 | 참고 | Intel Mac Homebrew(`/usr/local` 사용자 소유) 대안 설치 경로 검토 | `tools/install.sh` | 추후 검토 |
| 추후 | 참고 | `_reconnect` 캡티브 포털 감지 및 실패 상세 로깅 고도화 | `bin/secure-access` | 추후 검토 |
| 추후 | 참고 | 단일 파일(`bin/secure-access`) 모듈화 및 CI 정적 검사(`shellcheck`/`ruff`) | `.github/workflows/test.yml` | 추후 검토 |

---

## 1단계: 확인된 버그 및 경합 조건

### 1. `notify()` 한글 알림 실패 (`osascript` syntax error -2741)
- **원인**: `json.dumps(text)`의 기본 옵션(`ensure_ascii=True`)이 한글을 `\uXXXX`로 이스케이프하지만, AppleScript는 `\uXXXX`를 인식하지 못해 모든 한글 알림이 실패하고 `stderr=DEVNULL`에 가려졌습니다.
- **조치**: AppleScript `on run argv`로 메시지를 인자(`--`, `text`) 전달하여 한글·따옴표·개행 처리와 인젝션 방지를 동시에 보장합니다.

### 2. `vpn down` → `vpn select` 시 감시 프로세스(`_watch`) 경합
- **원인**: `cmd_down()`이 `_watch` 종료를 기다리지 않고 즉시 반환하며, `_watch`는 자신이 감시하던 `openvpn` PID를 구분하지 않은 채 최대 10초(`TICK × 2`) 폴링 후 무조건 `session.json`을 삭제했습니다. 빠르게 재연결하면 이전 `_watch`가 새 `openvpn`을 보고 계속 살아남아 중복 감시가 돌거나, 새 `session.json`을 삭제할 수 있었습니다.
- **조치**:
  - `cmd_up`이 `ovpn_pid`를 `_watch`로 전달하고, `_watch`는 `cli_pid() != ovpn_pid`이면 즉시 종료합니다.
  - `_watch`에 `SIGTERM` 핸들러를 추가하고, `cmd_down()`이 `openvpn` 종료 후 `_watch`에 `SIGTERM`을 보내 토큰 폐기·정리 완료를 짧게 대기합니다.
  - `cmd_watch`가 정책 위반·한도 초과로 직접 `stop_cli()`를 호출한 경우 추가 10초 대기 없이 즉시 종료 절차로 진입합니다.
  - `session.json` 삭제 시 `watch_pid == os.getpid()`인지 확인해 다른 세션의 상태 파일을 지우지 않습니다.

### 3. `vpn report`의 `user_id` 가림 보완
- **원인**: `v0.3.1`에서 연결 직후 사용자 폴더의 `auth` 파일을 삭제하도록 강화하면서 `known_private()`가 `auth` 파일에서 `user_id`를 읽지 못하게 되었고, `openvpn.log`에 `AUTH_FAILED,<접속키>:<아이디>`가 남았을 때 아이디가 그대로 노출될 수 있었습니다.
- **조치**: `redact()`에서 `AUTH_FAILED,` 뒤의 자격증명 문자열과 `<가림>:<값>` 형태를 패턴으로 가립니다.

### 4. 파일 핸들 미닫힘(`ResourceWarning`) 및 `vpn status` TOCTOU 크래시
- **원인**: `cli_pid()`, `watcher_pid()`, `reconnect_pid()`, `cmd_status()`에서 `open()`을 컨텍스트 매니저 없이 사용했고, `cmd_status()`는 `watcher_pid()` 확인 직후 `session.json`이 사라지면 `FileNotFoundError`로 크래시했습니다.
- **조치**: 모든 파일 열기를 `with open(...)`으로 정리하고 `read_session()` 헬퍼로 안전하게 읽습니다.

### 5. 테스트 임시 폴더 정리 및 `-W error` 적용
- **원인**: `tests/test_client.py`와 `tests/test_python.sh`가 생성한 `/tmp` 임시 디렉터리를 종료 시 삭제하지 않았고, 경고(`ResourceWarning` 등)가 테스트 실패로 잡히지 않았습니다.
- **조치**: `atexit`/`trap`으로 임시 폴더를 자동 정리하고, `Makefile`의 `test` 타깃에 Python `-W error`를 적용합니다.

---

## 2단계: 운영성 및 UX 개선

### 6. `watch.log` 로테이션 및 `0600` 권한
- `~/.config/secure-access/watch.log`가 무한 증가하지 않도록 512KB 초과 시 `watch.log.1`로 로테이션하고, 파일 권한을 명시적으로 `0600`으로 유지합니다.

### 7. `vpn status` 남은 세션 시간·트래픽 한도 표시
- `cmd_watch`가 `session.json`에 유효 세션 시간 한도(`session_limit_sec`)와 트래픽 한도(`traffic_limit_kb`)를 기록하고, `vpn status`에서 남은 시간과 현재 트래픽 사용량을 함께 표시합니다.

### 8. `vpn logs` 하위 명령 추가
- `vpn logs [watch|openvpn] [-n 줄수] [-f]` 명령으로 `watch.log`와 `/var/log/secure-access/openvpn.log`를 터미널에서 바로 조회·추적할 수 있게 합니다.

### 9. `vpn check` 조치 가이드 보강 및 `vpn setup` `RECONNECT` 지원
- 방화벽 꺼짐, 화면보호기 `idleTime` 미설정(macOS 14/15+ 포함), 다중 NIC 감지 시 바로 해결할 수 있는 설정 경로·명령 안내를 출력합니다.
- `vpn setup`에서 자동 재연결 여부(`RECONNECT`, `on`/`off`)도 함께 설정할 수 있게 합니다.

### 10. 설치·업데이트·제거 스크립트 정합성 보완
- `sbin/secure-access-up.in`의 `check_root_owned` 목록에 `MagicCryptoV22.dll.lic`를 포함하고, `tests/test_wrapper.sh`에서 `tools/install.sh`의 `FILES` 목록과 일치하는지 자동 검증합니다.
- `tools/uninstall.sh`에서 남아 있는 `_watch`/`_reconnect` 백그라운드 프로세스도 안전하게 종료합니다.
- `tools/update.sh`에서 최신 버전일 때도 앱의 `openvpn`과 복사본의 SHA-256이 다르면 `make install` 재실행을 명확히 안내합니다.

---

## 추후 검토 항목

- **Intel Mac Homebrew(`/usr/local`) 환경 지원**: `/usr/local`이 사용자 소유인 환경에서도 동작하도록 `/Library/Application Support/secure-access-root` 등 별도 root 전용 prefix 지원 검토.
- **캡티브 포털 감지**: `_reconnect`의 `server_reachable()`이 TCP 연결 외에 관리 서버 HTTP/TLS 응답까지 확인해 카페·호텔 Wi-Fi 로그인 페이지에서의 조기 로그인 열림 방지.
- **구조화 및 정적 분석**: 기능 확장에 따른 `bin/secure-access` 모듈 분리 및 CI에 `shellcheck`/`ruff` 도입.
