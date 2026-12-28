# NAVER Cloud Secure Access 터미널 연결
#   make setup      설정 (지역·접속 키 — 앱 설정에서 기본값을 가져옴)
#   make install    설치 (맞는 Python 이 없으면 설치 + openvpn root 복사본 + root 래퍼 + sudoers + 클라이언트 + vpn 명령)  [sudo]
#   make alias      vpn 명령을 secure-access 로 연결 (다른 이름: ALIAS=sa)  [sudo]
#   make uninstall  제거 (설정 유지)  [sudo]
#   make purge      제거 + 설정 삭제  [sudo]
#   make status     상태 (앱 세션도 표시)
#   make check      이 맥의 기기 정책 항목 점검
#   make test       테스트 (실제 로그인·연결 없음)
# 맞는 Python 으로 실행 (setup 은 없으면 설치, 나머지는 찾기만)
PYRUN = py="$$(PYTHON="$(PYTHON)" bash tools/python.sh $(1))" && "$$py"
.DEFAULT_GOAL := help
help:
	@sed -n '2,9p' Makefile | sed 's/^# //'
setup:
	@$(call PYRUN,) ./bin/secure-access setup
install:
	@ALIAS="$(ALIAS)" PYTHON="$(PYTHON)" bash tools/install.sh
alias:
	@bash tools/alias.sh "$(or $(ALIAS),vpn)"
uninstall:
	@bash tools/uninstall.sh
purge: uninstall
	rm -rf "$(HOME)/.config/secure-access" "$(HOME)/Library/Application Support/secure-access"
status:
	@$(call PYRUN,--find) ./bin/secure-access status
check:
	@$(call PYRUN,--find) ./bin/secure-access check
test:
	@$(call PYRUN,--find) -m unittest discover -s tests -p 'test_*.py' -v
	@bash tests/test_wrapper.sh
	@bash tests/test_alias.sh
	@bash tests/test_python.sh
.PHONY: help setup install alias uninstall purge status check test
