# NAVER Cloud Secure Access 터미널 연결
#   도움말은 아래 '##' 설명으로 만든다 — '##@ 묶음 이름', '명령: ## 이모지 설명'. 색은 터미널에서만(NO_COLOR 로 끔).
# 맞는 Python 으로 실행 (setup 은 없으면 설치, 나머지는 찾기만)
PYRUN = py="$$(PYTHON="$(PYTHON)" bash tools/python.sh $(1))" && "$$py"
.DEFAULT_GOAL := help

##@ 처음 설치
setup: ## 🔑 설정: 지역·접속 키 (앱 설정에서 기본값을 가져옴)
	@$(call PYRUN,) ./bin/secure-access setup
install: ## 📦 설치: 클라이언트 + vpn 명령, 맞는 Python 이 없으면 함께 (다른 이름: ALIAS=sa) [sudo]
	@ALIAS="$(ALIAS)" PYTHON="$(PYTHON)" bash tools/install.sh

##@ 평소에
update: ## 🚀 최신 릴리스로 업데이트 (설정·명령 이름 유지) [sudo]
	@bash tools/update.sh
status: ## 📡 설치·연결 상태 (앱 세션도 표시)
	@$(call PYRUN,--find) ./bin/secure-access status
check: ## 🩺 이 맥의 기기 정책 항목 점검 (로그인 없음)
	@$(call PYRUN,--find) ./bin/secure-access check
alias: ## 🔗 vpn 명령 연결 (다른 이름: ALIAS=sa) [sudo]
	@bash tools/alias.sh "$(or $(ALIAS),vpn)"

##@ 제거
uninstall: ## 🧹 제거 (설정은 유지) [sudo]
	@bash tools/uninstall.sh
purge: uninstall ## 💣 제거 + 설정까지 삭제 [sudo]
	rm -rf "$(HOME)/.config/secure-access" "$(HOME)/Library/Application Support/secure-access"

##@ 개발
test: ## 🧪 테스트 (실제 로그인·연결 없음)
	@$(call PYRUN,--find) -W error -m unittest discover -s tests -p 'test_*.py' -v
	@bash tests/test_wrapper.sh
	@bash tests/test_alias.sh
	@bash tests/test_python.sh
	@bash tests/test_update.sh
	@bash tests/test_help.sh
help: ## 💡 이 도움말
	@bash tools/help.sh Makefile
.PHONY: help setup install update alias uninstall purge status check test
