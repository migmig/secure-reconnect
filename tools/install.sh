#!/bin/bash
#
# tools/install.sh — 'make install' 이 호출. sudo 가 필요한 단계만 sudo 로 한다.
#   1) 앱 서명 확인(Team ID) → 앱의 vpn 폴더를 root 소유 복사본으로 (/usr/local/libexec/secure-access/bin)
#   2) root 래퍼 /usr/local/sbin/secure-access-up + /etc/sudoers.d/secure-access (정해진 인자만 NOPASSWD)
#   3) 맞는 Python 이 없으면 설치 (tools/python.sh — sudo 없이, 1·2 사이에)
#   4) 클라이언트 /usr/local/bin/secure-access + 짧은 이름 vpn (다른 이름: ALIAS=sa, 없이: ALIAS=-)
#
set -euo pipefail
PROJ="$(cd "$(dirname "$0")/.." && pwd)"
APP="/Applications/NAVER Cloud Secure Access.app"
VPN="$APP/Contents/Resources/vpn"
TEAM="RX8JGWX6RU"                 # NAVER CLOUD Secure Access 1.2.7 서명 Team ID (Ncurity)
PREFIX=/usr/local
LIBROOT="$PREFIX/libexec/secure-access"
LIBEXEC="$LIBROOT/bin"            # 경로에 'vpn/openvpn' 이 들어가지 않게 'bin' (naver-vpn 의 pkill 패턴과 안 겹침)
SBIN="$PREFIX/sbin"; BIN="$PREFIX/bin"; SUDOERSD=/etc/sudoers.d
REALUSER="$(id -un)"; HOMEDIR="$HOME"
ALIAS_NAME="${ALIAS:-}"           # 비어 있으면 vpn (전에 다른 이름으로 설치했으면 그 이름)
FILES="openvpn dns-updown openssl.cnf MCProvider.dylib libMagicCrypto.dylib MagicCryptoV22.dll.lic libssl.3.dylib libcrypto.3.dylib liblz4.1.dylib liblzo2.2.dylib"

say(){ printf '│  %s\n' "$*"; }
die(){ printf '❌ %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" != 0 ] || die "'sudo make install' 말고 'make install' 로 실행하세요."
[ -d "$VPN" ] || die "앱이 없습니다: $APP"
[[ "$REALUSER" =~ ^[a-z_][a-z0-9_.-]*$ ]] || die "지원하지 않는 사용자명: $REALUSER"
[[ "$HOMEDIR" =~ ^/[A-Za-z0-9_./-]+$ ]] || die "지원하지 않는 홈 경로: $HOMEDIR"

printf '\n╭─ 🛡  Secure Access 터미널 연결 설치 ──────────────\n'
say "1) 앱 서명 확인"
codesign --verify --deep --strict "$APP" || die "앱 서명 검증 실패 — 앱을 다시 설치하세요."
team="$(codesign -dv "$APP" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
[ "$team" = "$TEAM" ] || die "앱 서명 Team ID 가 다릅니다 ($team ≠ $TEAM)."
ver="$(defaults read "$APP/Contents/Info" CFBundleShortVersionString 2>/dev/null || echo ?)"
say "   ✅ 서명 OK (Team $TEAM, 앱 $ver)"
[ "$ver" = "1.2.7" ] || say "   ⚠️  이 도구는 앱 1.2.7 을 분석해 만들었습니다 — 로그인·정책 흐름이 바뀌었을 수 있어요."

# 래퍼·클라이언트가 들어갈 폴더와 그 위가 사용자 쓰기 가능하면 NOPASSWD 가 root 셸이 된다
for d in "$PREFIX" "$SBIN" "$BIN" "$SUDOERSD"; do
  [ ! -e "$d" ] || { [ "$(stat -f %u "$d")" = 0 ] && case "$(stat -f %Lp "$d")" in *[2367]?|*?[2367]) false;; *) true;; esac; } \
    || die "$d 가 root 전용이 아닙니다 (Intel Homebrew 의 /usr/local 등) — 설치를 멈춥니다."
done

# 짧은 이름은 sudo 전에 확인한다. 기본 이름을 다른 프로그램이 쓰고 있으면 덮어쓰지 않고 멈춘다.
[ -n "$ALIAS_NAME" ] || ALIAS_NAME="$(bash "$PROJ/tools/alias.sh" --default)"
if [ "$ALIAS_NAME" != "-" ]; then
  bash "$PROJ/tools/alias.sh" --check "$ALIAS_NAME" || die "다른 이름으로 설치: make install ALIAS=sa (짧은 이름 없이: ALIAS=-)"
  say "   명령 이름: $ALIAS_NAME (바꾸려면 make install ALIAS=이름)"
fi

# 맞는 Python 준비도 sudo 전에 (사용자 권한으로 설치)
PYLINE="$(bash "$PROJ/tools/python.sh" --shebang)" || die "Python 준비 실패 — 직접 지정: make install PYTHON=/경로/python3"
[ "$PYLINE" = "/usr/bin/env python3" ] || [[ "$PYLINE" =~ ^/[A-Za-z0-9@_./+-]+$ ]] || die "지원하지 않는 Python 경로: $PYLINE"
say "   ✅ Python          $($PYLINE --version 2>&1) ($PYLINE)"

say "2) 관리자 권한 — 맥 로그인 암호를 물을 수 있습니다 (VPN 암호 아님)"
sudo -v || die "sudo 인증 실패 (터미널에서 직접 'make install' 하세요)"

STAGE="$(mktemp -d /tmp/secure-access-install.XXXXXX)"
trap 'rm -rf "$STAGE"' EXIT
for f in $FILES; do cp -p "$VPN/$f" "$STAGE/$f"; done
sudo install -d -o root -g wheel -m 0755 "$PREFIX/libexec" "$LIBROOT" "$LIBEXEC"
for f in $FILES; do
  mode=0644; case "$f" in openvpn|dns-updown) mode=0755;; esac
  sudo install -o root -g wheel -m "$mode" "$STAGE/$f" "$LIBEXEC/$f"
done
# 복사본 검증: 서명된 바이너리는 Team ID 로, 나머지는 (서명이 확인된) 앱의 파일과 해시 비교
fail_libexec(){ sudo rm -rf "$LIBEXEC"; die "$@"; }
for f in openvpn MCProvider.dylib libMagicCrypto.dylib libssl.3.dylib libcrypto.3.dylib liblz4.1.dylib liblzo2.2.dylib; do
  codesign --verify -R="anchor apple generic and certificate leaf[subject.OU] = \"$TEAM\"" "$LIBEXEC/$f" \
    || fail_libexec "복사본 서명 검증 실패: $f"
done
codesign --verify --deep --strict "$APP" || fail_libexec "복사 중 앱이 바뀌었습니다 — 다시 설치하세요."
for f in $FILES; do
  [ "$(shasum -a 256 < "$VPN/$f")" = "$(shasum -a 256 < "$LIBEXEC/$f")" ] || fail_libexec "복사본 해시 불일치: $f"
done
printf 'app_version=%s\n' "$ver" | sudo tee "$LIBROOT/VERSION" >/dev/null
say "   ✅ openvpn 복사본  $LIBEXEC (root 소유)"

GEN="$STAGE/secure-access-up"
sed -e "s#@USER@#$REALUSER#g" -e "s#@HOME@#$HOMEDIR#g" -e "s#@LIBEXEC@#$LIBEXEC#g" "$PROJ/sbin/secure-access-up.in" > "$GEN"
bash -n "$GEN"
sudo install -o root -g wheel -m 0755 "$GEN" "$SBIN/secure-access-up"
say "   ✅ root 래퍼       $SBIN/secure-access-up"

GEN="$STAGE/sudoers"
sed "s#@USER@#$REALUSER#g" "$PROJ/etc/secure-access.sudoers.in" > "$GEN"
sudo visudo -cf "$GEN" >/dev/null || die "sudoers 문법 오류"
sudo install -o root -g wheel -m 0440 "$GEN" "$SUDOERSD/secure-access"
say "   ✅ sudoers         $SUDOERSD/secure-access (--up/--down/--cleanup 만)"

GEN="$STAGE/secure-access"
{ printf '#!%s\n' "$PYLINE"; tail -n +2 "$PROJ/bin/secure-access"; } > "$GEN"
sudo install -o root -g wheel -m 0755 "$GEN" "$BIN/secure-access"
say "   ✅ 클라이언트      $BIN/secure-access"
if [ "$ALIAS_NAME" != "-" ]; then
  bash "$PROJ/tools/alias.sh" "$ALIAS_NAME" || say "⚠️  별칭 없이 설치했습니다"
fi
[ -f "$HOME/.config/secure-access/config" ] || say "⚠️  설정이 없습니다 — 'make setup' 을 하세요."
printf '╰─ 🎉 설치 완료 — 연결: %s ─────────────\n\n' "$([ -L "$BIN/$ALIAS_NAME" ] && echo "$ALIAS_NAME" || echo secure-access)"
