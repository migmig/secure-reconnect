#!/bin/bash
# tools/update.sh — 임시 git 저장소와 가짜 설치로 검사 (네트워크·sudo 없음)
set -u
SRC="$(cd "$(dirname "$0")/.." && pwd)"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT; pass=0; fail=0
ok(){ if [ "$2" = "$3" ]; then pass=$((pass+1)); echo "  ✅ $1"; else fail=$((fail+1)); echo "  ❌ $1 ($2 ≠ $3)"; fi; }
export GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_CONFIG_NOSYSTEM=1 ALLOW_ROOT=1
git config --global user.name t; git config --global user.email t@example.invalid
O="$T/origin"; W="$T/work"; B="$T/bin"; mkdir -p "$O/bin" "$O/tools" "$B"
git init -q "$O"; git -C "$O" symbolic-ref HEAD refs/heads/main
rel(){ # 버전 [태그]
  printf '#!/bin/sh\nVERSION = "%s"\n' "$1" > "$O/bin/secure-access"; cp "$SRC/tools/update.sh" "$O/tools/"
  git -C "$O" add -A; git -C "$O" commit -qm "버전 $1"; [ -z "${2:-}" ] || git -C "$O" tag "$2"; }
installed(){ printf '#!/bin/sh\necho "secure-access %s (앱)"\n' "$1" > "$B/secure-access"; chmod +x "$B/secure-access"; }
printf '#!/bin/sh\nexit 0\n' > "$T/ps-idle"
printf '#!/bin/sh\necho "/usr/local/libexec/secure-access/bin/openvpn --config x"\n' > "$T/ps-up"; chmod +x "$T"/ps-*
echo 'echo "ALIAS=$ALIAS" >> "$LOG"' > "$T/install.sh"; export LOG="$T/log"
run(){ : > "$LOG"; BIN="$B" INSTALL="$T/install.sh" PS="$T/${1:-ps-idle}" bash "$W/tools/update.sh" >"$T/out" 2>&1; }
ver(){ sed -n 's/^VERSION = "\(.*\)"/\1/p' "$W/bin/secure-access"; }

rel 0.1.0; git clone -q "$O" "$W"; installed 0.1.0; ln -s secure-access "$B/vpn"
run; ok "릴리스가 없으면 멈춤" "$?-$(cat "$LOG")" 1-
rel 0.9.0 v0.9.0; rel 0.10.0 v0.10.0; rel 0.11.0 v0.11.0-rc1; rel 0.12.0
run ps-up; ok "연결 중이면 멈춤" "$?-$(ver)" 1-0.1.0
echo x >> "$W/bin/secure-access"; run; ok "고친 파일이 있으면 멈춤" "$?-$(cat "$LOG")" 1-
git -C "$W" checkout -q -- .
git -C "$W" checkout -qb dev; run; ok "main 이 아니면 멈춤" "$?-$(cat "$LOG")" 1-; git -C "$W" checkout -q main
run; ok "최신 정식 릴리스까지만 받아 설치 (0.10 > 0.9, rc·미출시 제외)" "$?-$(ver)-$(cat "$LOG")" 0-0.10.0-ALIAS=
installed 0.10.0; run; ok "이미 최신이면 설치하지 않음" "$?-$(cat "$LOG")" 0-
installed 0.1.0; rm "$B/vpn"; run; ok "짧은 이름 없이 쓰면 그대로 유지" "$?-$(cat "$LOG")" 0-ALIAS=-
rm "$B/secure-access"; run; ok "설치 전이면 기본 이름으로 설치" "$?-$(cat "$LOG")" 0-ALIAS=
rel 0.13.0 v0.13.0; git -C "$W" commit -q --allow-empty -m local
run; ok "따로 만든 커밋이 있으면 멈춤" "$?-$(ver)-$(cat "$LOG")" 1-0.10.0-
rm -rf "$W/.git"; run; ok "git 폴더가 아니면 안내" "$?-$(grep -c 'git clone' "$T/out")" 1-1
echo "update: $pass passed, $fail failed"; [ $fail = 0 ]
