#!/bin/bash
# tools/python.sh — 가짜 python·uv·brew·curl 로 검사 (실제 설치·네트워크 없음)
# 경우마다 임시 폴더 안에 새 폴더를 쓴다 (임시 폴더는 macOS 가 정리)
set -u
cd "$(dirname "$0")/.."; ROOT="$(mktemp -d)"; trap 'rm -rf "$ROOT"' EXIT; pass=0; fail=0; n=0; PY=
ok(){ if [ "$2" = "$3" ]; then pass=$((pass+1)); echo "  ✅ $1"; else fail=$((fail+1)); echo "  ❌ $1 ($2 ≠ $3)"; fi; }
fake(){ mkdir -p "$(dirname "$1")"; printf '#!/bin/sh\n%s\n' "$2" > "$1"; chmod +x "$1"; }
new(){ n=$((n+1)); T="$ROOT/$n"; mkdir -p "$T/bin" "$T/tmp"; fake "$T/bin/python3" 'exit 1'; }   # 기본 python3 는 구버전
run(){ env PYTHON="$PY" HOME="$T/home" TMPDIR="$T/tmp" PATH="$T/bin:/usr/bin:/bin" PY_DIRS="$T/sys" T="$T" \
  bash tools/python.sh "$@" 2>/dev/null </dev/null; }
installs(){ if [ -e "$T/log" ]; then wc -l < "$T/log" | tr -d ' '; else echo 0; fi; }
# 설치하면 $T/new/python3.13 이 생기는 가짜 uv
UV='case "$2" in
install) echo "$@" >> "$T/log"; mkdir -p "$T/new"; printf "#!/bin/sh\nexit 0\n" > "$T/new/python3.13"; chmod +x "$T/new/python3.13";;
find) [ -x "$T/new/python3.13" ] && echo "$T/new/python3.13";; esac'

new; fake "$T/bin/python3" 'exit 0'; fake "$T/bin/uv" "$UV"
ok "python3 가 맞으면 그대로" "$(run)" "$T/bin/python3"
ok "그때 첫 줄은 env python3" "$(run --shebang)" "/usr/bin/env python3"
ok "설치하지 않음" "$(installs)" 0
new; fake "$T/sys/python3.12" 'exit 0'; fake "$T/bin/uv" "$UV"
ok "버전이 안 맞으면 설치된 다른 Python" "$(run --shebang)" "$T/sys/python3.12"
ok "다른 Python 이 있으면 설치하지 않음" "$(installs)" 0
new; fake "$T/bin/uv" "$UV"
run --find >/dev/null; ok "--find 는 설치하지 않고 실패" "$?-$(installs)" 1-0
ok "없으면 uv 로 설치해 그 경로로 고정" "$(run --shebang)-$(installs)" "$T/new/python3.13-1"
ok "다시 실행하면 설치한 것을 씀" "$(run)-$(installs)" "$T/new/python3.13-1"
new; fake "$T/bin/uv" 'exit 1'
out="$(run)"; ok "설치 실패면 멈춤" "$?-$out" 1-
new; fake "$T/bin/brew" 'case "$1" in
install) mkdir -p "$T/brew/bin"; printf "#!/bin/sh\nexit 0\n" > "$T/brew/bin/python3.13"; chmod +x "$T/brew/bin/python3.13";;
--prefix) echo "$T/brew";; esac'
ok "uv 가 없으면 Homebrew" "$(run)" "$T/brew/bin/python3.13"
new; fake "$T/uv" "$UV"
fake "$T/bin/curl" 'while [ "$1" != -o ]; do shift; done
echo "mkdir -p \"\$UV_UNMANAGED_INSTALL\" && cp \"\$T/uv\" \"\$UV_UNMANAGED_INSTALL/uv\"" > "$2"'
ok "둘 다 없으면 임시로 받은 uv" "$(run)" "$T/new/python3.13"
new; fake "$T/my/python3" 'exit 0'
PY="$T/my/python3"; ok "PYTHON= 으로 지정" "$(run --shebang)" "$T/my/python3"
PY="$T/bin/python3"; out="$(run)"; ok "지정한 Python 이 안 맞으면 멈춤" "$?-$out" 1-
echo "python: $pass passed, $fail failed"; [ $fail = 0 ]
