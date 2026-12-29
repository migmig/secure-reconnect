"""secure-access 클라이언트 테스트 — 가짜 Secure Access 서버로 전체 흐름을 돌린다.
실제 서버·SSO·openvpn·sudo 는 건드리지 않는다."""
import atexit
import base64
import contextlib
import datetime as dt
import hashlib
import http.server
import importlib.machinery
import importlib.util
import io
import json
import os
import shutil
import signal
import socket
import ssl
import stat
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from unittest import mock
import urllib.error
import urllib.parse
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def free_port():
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    p = s.getsockname()[1]
    s.close()
    return p


TMP = tempfile.mkdtemp(prefix="sa-test-")
atexit.register(shutil.rmtree, TMP, True)
os.environ.update({
    "SA_CONF_DIR": TMP + "/conf", "SA_PROF_DIR": TMP + "/prof", "SA_RUN_DIR": TMP + "/run",
    "SA_WRAPPER": ROOT + "/sbin/secure-access-up.in", "SA_OVPN_LOG": TMP + "/openvpn.log",
    "SA_REDIRECT_PORT": str(free_port()), "NO_COLOR": "1",
})
loader = importlib.machinery.SourceFileLoader("sa", ROOT + "/bin/secure-access")
spec = importlib.util.spec_from_loader("sa", loader)
sa = importlib.util.module_from_spec(spec)
loader.exec_module(sa)

TOKEN = "tok-" + "x" * 40
ACCESS_KEY = "test-key-01"
USER_ID = "gcuser01"
# 실제 프로필과 같은 지시어 구성(값은 가짜)
PROFILE = """client
dev tun
proto tcp4-client
remote vpn.example.com 443
auth-user-pass
auth-nocache
management 127.0.0.1 7501
pull-filter ignore "peer-id"
verb 4       # ( comment )
<ca>
-----BEGIN CERTIFICATE-----
AAAA
-----END CERTIFICATE-----
</ca>
"""


def role_token(**claims):
    body = base64.urlsafe_b64encode(json.dumps(claims).encode()).decode().rstrip("=")
    return "h." + body + ".s"


class Fake:
    """가짜 Secure Access 관리 서버 상태."""

    def __init__(self):
        self.calls, self.challenge, self.fail_reports, self.revoked = [], None, [], 0
        self.role = {"is_sa": True, "is_tenant_admin": False, "non_connected": False, "appeal_status": 0}
        self.policy = {"policies": {"device_security": None, "app_control": None, "time_region": None},
                       "mac_address": [], "global_policy": {"session_traffic": {}}}
        self.sources = [{"target_type": "account", "target_id": "acc-123", "name": "개발망"}]


def make_server(fake):
    class H(http.server.BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def _send(self, code, obj):
            b = json.dumps(obj).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(b)))
            self.end_headers()
            self.wfile.write(b)

        def _body(self):
            n = int(self.headers.get("Content-Length") or 0)
            return json.loads(self.rfile.read(n) or b"{}")

        def _authed(self):
            return self.headers.get("Authorization") == "Bearer " + TOKEN

        def do_POST(self):
            p, body = self.path, self._body()
            fake.calls.append(("POST", p, body))
            if p == "/accapi/api/v1/tenant/getinfo":
                if body.get("secure_access_key") != ACCESS_KEY:
                    return self._send(404, {"err_msg": "not found"})
                return self._send(200, {"sso_tenant_id": "tid-1", "sso_client_id": "cid-1"})
            if p == "/accapi/api/v1/tenant/sso/token":
                ok = (body.get("code") == "the-code" and body.get("application_type") == "sa-agent"
                      and body.get("redirect_uri") == sa.REDIRECT_URI
                      and base64.urlsafe_b64encode(hashlib.sha256(body["code_verifier"].encode()).digest()).decode().rstrip("=") == fake.challenge)
                return self._send(200, {"access_token": TOKEN}) if ok else self._send(400, {"err_msg": "bad pkce"})
            if p == "/accapi/api/v1/tenant/sso/userinfo":
                if not self._authed():
                    return self._send(401, {})
                return self._send(200, {"user_id": USER_ID, "role_token": role_token(**fake.role)})
            if p == "/accapi/api/v1/tenant/sso/revoke":
                fake.revoked += 1
                return self._send(200, {})
            self._send(404, {})

        def do_PUT(self):
            body = self._body()
            fake.calls.append(("PUT", self.path, body))
            if self.path == "/accapi/api/v1/tenant/service/failcount" and self._authed():
                fake.fail_reports.append(body)
                return self._send(200, {"locked": False})
            self._send(404, {})

        def do_GET(self):
            p = self.path
            fake.calls.append(("GET", p, None))
            if p == "/ctrapi/api/v1/public_ip":
                return self._send(200, {"public_ip": "203.0.113.7"})
            if not self._authed() or self.headers.get("TenantId") != "tid-1":
                return self._send(401, {})
            if p == "/accapi/api/v1/tenant/service/usercheck":
                return self._send(200, {})
            if p == "/ctrapi/api/v1/access_sources":
                return self._send(200, {"sources": fake.sources})
            if p in ("/ctrapi/api/v1/access_sources/account/acc-123/policy",
                     "/ctrapi/api/v1/access_sources/group/grp-7/policy"):
                return self._send(200, fake.policy)
            if p == "/ctrapi/api/v1/server/time":
                return self._send(200, {"serverTime": "2026-12-23T10:00:00.123456789+09:00"})
            if p == "/ctrapi/api/v1/profile":
                return self._send(200, {"ovpn_name": "tenant_0001.ovpn",
                                        "ovpn_content": base64.b64encode(PROFILE.encode()).decode()})
            self._send(404, {})

    class S(http.server.ThreadingHTTPServer):
        def server_bind(self):  # getfqdn 생략(느린 역방향 DNS)
            import socketserver
            socketserver.TCPServer.server_bind(self)
            self.server_name, self.server_port = "127.0.0.1", self.server_address[1]
    srv = S(("127.0.0.1", 0), H)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return srv


def browser(fake):
    """가짜 브라우저: authorize URL 의 challenge 를 서버에 알리고, 리다이렉트 포트로 code 를 보낸다."""
    def open_browser(url):
        q = urllib.parse.parse_qs(urllib.parse.urlparse(url).query)
        assert q["redirect_uri"] == [sa.REDIRECT_URI] and q["code_challenge_method"] == ["S256"]
        assert q["scope"] == ["profile groups"] and q["response_type"] == ["code"]
        fake.challenge = q["code_challenge"][0]

        def go():
            with urllib.request.urlopen(sa.REDIRECT_URI + "/?code=the-code&state=", timeout=5) as r:
                r.read()
        threading.Thread(target=go, daemon=True).start()
    return open_browser


class Probe:
    """가짜 기기 상태. 기본은 모두 정상."""
    def __init__(self, **kw):
        self.fw, self.ss, self.locked, self.idle = True, True, False, 0
        self.procs, self.usb_list, self.nic_list = ["Finder", "zsh"], [], [{"name": "en0", "status": "active"}]
        self.mac_list = ["AA-BB-CC-DD-EE-FF"]
        self.__dict__.update(kw)

    def device(self):
        return {"osType": "darwin", "osRelease": "27", "manufacturer": "Apple", "username": "migmig", "fullName": "Mig"}

    def firewall(self):
        return [{"name": "global", "enabled": self.fw}]

    def screensaver_on(self):
        if self.ss == "error":
            raise RuntimeError("Command failed: defaults -currentHost read com.apple.screensaver idleTime\n"
                               "Domain 'com.apple.screensaver' not found.")
        return self.ss

    def os_password_set(self):
        return True

    def processes(self):
        return self.procs

    def usb(self):
        return self.usb_list

    def nics(self):
        return self.nic_list

    def macs(self):
        return self.mac_list

    def idle_seconds(self):
        return self.idle

    def screen_locked(self):
        return self.locked

    def local_address_to(self, ip):
        return "192.168.0.10"


def device_policy(**os_policy):
    return {"name": "단말 기본 요건", "device_accounts": [], "manufacturers": [],
            "os_requirement": {"macos": {"allowed": True, "min_version": None}, "windows": {"allowed": True, "patches": []}},
            "os_policy": dict({"firewall": False, "os_password": False, "screen_saver": False, "screen_lock": False}, **os_policy),
            "media_control": {"allowed_nics": True, "allowed_usb": True}, "disconnect_on": {"public_ip_change": True}}


class FlowTest(unittest.TestCase):
    def setUp(self):
        self.fake = Fake()
        self.srv = make_server(self.fake)
        os.makedirs(sa.CONF_DIR, exist_ok=True)
        with open(sa.CONF, "w") as f:
            f.write('REGION="capital"\nACCESS_KEY="%s"\nTARGET=""\nBASE_URL="http://127.0.0.1:%d"\n'
                    % (ACCESS_KEY, self.srv.server_address[1]))
        self._pre = sa.preflight
        sa.preflight = lambda: None          # 이 맥의 실제 앱 세션 검사는 건너뛴다
        self.launched, self.watch = [], []

    def tearDown(self):
        sa.preflight = self._pre
        self.srv.shutdown()
        self.srv.server_close()
        sa.remove_conn_files()

    def launcher(self):
        st_a, st_p = os.stat(sa.AUTH), os.stat(sa.PROFILE)
        with open(sa.AUTH, encoding="utf-8") as fa, open(sa.PROFILE, encoding="utf-8") as fp:
            self.launched.append({"auth": fa.read(), "profile": fp.read(),
                                  "auth_mode": stat.S_IMODE(st_a.st_mode), "profile_mode": stat.S_IMODE(st_p.st_mode),
                                  "dir_mode": stat.S_IMODE(os.stat(sa.PROF_DIR).st_mode)})
        return 0

    def up(self, probe=None, args=(), typed=None):
        out = io.StringIO()
        keys = iter(typed or [])
        tty = mock.Mock(isatty=lambda: typed is not None)
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out), \
                mock.patch("builtins.input", lambda *_: next(keys)), mock.patch.object(sa.sys, "stdin", tty):
            try:
                rc = sa.cmd_up(list(args), open_browser=browser(self.fake), probe=probe or Probe(), launcher=self.launcher,
                               waiter=lambda: ("CONNECTED", "10.255.0.9", "198.51.100.1", 1766451600),
                               watcher=self.watch.append)
            except sa.Fail as e:
                print(e)
                rc = 1
        return rc, out.getvalue()

    def test_connect_happy_path(self):
        self.fake.policy["policies"]["device_security"] = device_policy(firewall=True, screen_saver=True)
        rc, out = self.up()
        self.assertEqual(rc, 0, out)
        self.assertEqual(len(self.launched), 1)
        L = self.launched[0]
        # 인증 파일: 앱과 같은 형식, 토큰 원문은 없음
        self.assertEqual(L["auth"], "%s:%s\n%s" % (ACCESS_KEY, USER_ID, hashlib.sha256(TOKEN.encode()).hexdigest()))
        self.assertNotIn(TOKEN, L["auth"])
        self.assertEqual((L["auth_mode"], L["profile_mode"], L["dir_mode"]), (0o600, 0o600, 0o700))
        # 프로필: 서버 내용 + push-peer-info + 대상 setenv (앱의 save-ovpn 과 같음)
        self.assertTrue(L["profile"].startswith(PROFILE.rstrip()))
        self.assertTrue(L["profile"].rstrip().endswith(
            "push-peer-info\nsetenv UV_ZT_TARGET_TYPE account\nsetenv UV_ZT_TARGET_ID acc-123"))
        # 감시 프로세스로 넘기는 정보
        self.assertEqual(self.watch[0]["token"], TOKEN)
        self.assertEqual(self.watch[0]["source"]["target_id"], "acc-123")
        # 연결 성공 시 토큰은 폐기하지 않는다(감시가 연결 종료 때 폐기)
        self.assertEqual(self.fake.revoked, 0)
        self.assertEqual(self.fake.fail_reports, [])
        self.assertNotIn(TOKEN, out)
        self.assertIn("10.255.0.9", out)
        # 래퍼 복사 후 사용자 폴더의 인증·프로필 파일은 즉시 삭제
        self.assertFalse(os.path.exists(sa.AUTH))
        self.assertFalse(os.path.exists(sa.PROFILE))

    def two_sources(self):
        self.fake.sources = [{"target_type": "account", "target_id": "acc-999", "name": "운영망"},
                             {"target_type": "account", "target_id": "acc-123", "name": "개발망"}]

    def test_selected_target_is_remembered(self):
        self.two_sources()
        rc, out = self.up(typed=["9", "2"])            # 잘못된 번호 뒤 다시 입력
        self.assertEqual(rc, 0, out)
        cfg = sa.load_config()
        self.assertEqual((cfg["TARGET"], cfg["TARGET_NAME"]), ("account:acc-123", "개발망"))
        self.assertEqual((cfg["ACCESS_KEY"], cfg["REGION"]), (ACCESS_KEY, "capital"))   # 다른 설정은 그대로
        self.assertIn("BASE_URL", cfg)
        self.assertEqual(stat.S_IMODE(os.stat(sa.CONF).st_mode), 0o600)
        rc, out = self.up()                            # 두 번째: 입력 없이 같은 대상
        self.assertEqual(rc, 0, out)
        self.assertNotIn("고르세요", out)
        self.assertEqual(self.watch[1]["source"]["target_id"], "acc-123")

    def test_select_asks_again(self):
        self.two_sources()
        sa.update_config({"TARGET": "account:acc-999"})
        rc, out = self.up(args=["--select"], typed=["2"])
        self.assertEqual(rc, 0, out)
        self.assertEqual(sa.load_config()["TARGET"], "account:acc-123")

    def test_switch_from_account_to_group(self):
        self.fake.sources = [{"target_type": "account", "target_id": "acc-123", "name": "내계정"},
                             {"target_type": "group", "target_id": "grp-7", "name": "개발그룹"}]
        sa.update_config({"TARGET": "account:acc-123", "TARGET_NAME": "내계정"})
        rc, out = self.up()                            # 저장된 대상이면 바꾸는 법을 알려 준다
        self.assertEqual(rc, 0, out)
        self.assertIn("내계정 (개인)", out)
        self.assertIn("select", out)
        rc, out = self.up(args=["--select"], typed=["2"])
        self.assertEqual(rc, 0, out)
        self.assertIn("1) [개인] 내계정", out)
        self.assertIn("2) [그룹] 개발그룹", out)
        self.assertIn("setenv UV_ZT_TARGET_TYPE group\nsetenv UV_ZT_TARGET_ID grp-7", self.launched[1]["profile"])
        self.assertEqual(sa.load_config()["TARGET"], "group:grp-7")
        self.assertEqual(sa.saved_label(sa.load_config()), "개발그룹 (그룹)")
        rc, out = self.up()                            # 다음부터 묻지 않고 그룹으로
        self.assertEqual(rc, 0, out)
        self.assertEqual(self.watch[2]["source"]["target_id"], "grp-7")

    def test_select_with_single_target_says_so(self):
        rc, out = self.up(args=["--select"])
        self.assertEqual(rc, 0, out)
        self.assertIn("하나뿐", out)

    def test_saved_label_with_plain_name(self):
        self.assertEqual(sa.saved_label({"TARGET": "개발망"}), "개발망")

    def test_vanished_saved_target_asks_again(self):
        self.two_sources()
        sa.update_config({"TARGET": "account:gone"})
        rc, out = self.up(typed=["2"])
        self.assertEqual(rc, 0, out)
        self.assertIn("목록에 없습니다", out)
        self.assertEqual(sa.load_config()["TARGET"], "account:acc-123")

    def test_unknown_named_target_fails_and_keeps_saved(self):
        self.two_sources()
        sa.update_config({"TARGET": "account:acc-123"})
        rc, out = self.up(args=["없는망"])
        self.assertEqual(rc, 1)
        self.assertIn("운영망", out)
        self.assertEqual(sa.load_config()["TARGET"], "account:acc-123")

    def test_failed_connect_does_not_save_target(self):
        self.two_sources()
        self.fake.policy["policies"]["device_security"] = device_policy(firewall=True)
        rc, _ = self.up(Probe(fw=False), typed=["2"])
        self.assertEqual(rc, 1)
        self.assertEqual(sa.load_config()["TARGET"], "")

    def test_limit_option(self):
        rc, out = self.up(args=["--limit", "2", "개발망"])
        self.assertEqual((rc, self.watch[0]["limit_min"]), (0, 2), out)
        for bad in (["--limit"], ["--limit", "0"], ["--limit", "x"]):
            self.assertEqual(self.up(args=bad)[0], 1)
        self.assertEqual(len(self.launched), 1)

    def test_config_values_cannot_inject_lines(self):
        sa.update_config({"TARGET_NAME": 'x"\nACCESS_KEY="evil-key-1'})
        self.assertEqual(sa.load_config()["ACCESS_KEY"], ACCESS_KEY)

    def test_firewall_violation_is_reported_and_blocks(self):
        self.fake.policy["policies"]["device_security"] = device_policy(firewall=True)
        rc, out = self.up(Probe(fw=False))
        self.assertEqual(rc, 1)
        self.assertEqual(self.launched, [])
        self.assertEqual(self.fake.fail_reports, [{"user_id": USER_ID, "fail_count": 1,
                                                   "fail_reason": ["활성 방화벽이 없습니다."]}])
        self.assertEqual(self.fake.revoked, 1)
        self.assertFalse(os.path.exists(sa.AUTH))
        self.assertIn("활성 방화벽이 없습니다.", out)

    def test_check_error_counts_as_violation_like_app(self):
        # 12-22 앱 로그와 같은 경우: 화면보호기 설정 도메인이 없으면 '정책 검사 실패' 위반
        self.fake.policy["policies"]["device_security"] = device_policy(screen_saver=True)
        rc, _ = self.up(Probe(ss="error"))
        self.assertEqual(rc, 1)
        reason = self.fake.fail_reports[0]["fail_reason"][0]
        self.assertTrue(reason.startswith("정책 검사에 실패했습니다. Command failed: defaults"), reason)

    def test_locked_account_refused(self):
        self.fake.role["appeal_status"] = 1
        rc, out = self.up()
        self.assertEqual(rc, 1)
        self.assertIn("잠겨", out)
        self.assertEqual(self.fake.revoked, 1)
        self.assertFalse(any(c[1] == "/ctrapi/api/v1/profile" for c in self.fake.calls))

    def test_unknown_access_key(self):
        with open(sa.CONF, "a") as f:
            f.write('ACCESS_KEY="wrong-key-9"\n')
        rc, out = self.up()
        self.assertEqual(rc, 1)
        self.assertIn("접속 키를 찾을 수 없습니다", out)

    def test_time_policy_deny_all_blocks(self):
        self.fake.policy["policies"]["time_region"] = {"name": "t", "action": "deny",
                                                       "conditions": {"weekdays": [], "date_range": None, "countries": ["KR"]}}
        rc, out = self.up()
        self.assertEqual(rc, 1)
        self.assertIn("접속이 차단된 시간 정책입니다.", out)

    def test_hostile_target_id_refused(self):
        self.fake.sources = [{"target_type": "account", "target_id": "x $(id)", "name": "bad"}]
        rc, out = self.up()
        self.assertEqual(rc, 1)
        self.assertEqual(self.launched, [])

    def test_region_info_rejects_insecure_overrides(self):
        with self.assertRaises(sa.Fail):
            sa.region_info({"REGION": "capital", "BASE_URL": "http://evil.example.com"})
        with self.assertRaises(sa.Fail):
            sa.region_info({"REGION": "capital", "SSO_HOST": "evil.example.com/inject"})
        _, base, sso = sa.region_info({"REGION": "capital", "BASE_URL": "http://127.0.0.1:9999", "SSO_HOST": "sso.example.com"})
        self.assertEqual((base, sso), ("http://127.0.0.1:9999", "sso.example.com"))


class TlsTest(unittest.TestCase):
    def context(self, ca_count, capath=None, env=None, load_error=None):
        ctx = mock.Mock()
        ctx.cert_store_stats.return_value = {"x509_ca": ca_count}
        ctx.load_verify_locations.side_effect = load_error
        clean = {k: v for k, v in os.environ.items() if k not in ("SSL_CERT_FILE", "SSL_CERT_DIR")}
        clean.update(env or {})
        with mock.patch.dict(os.environ, clean, clear=True), \
                mock.patch.object(sa.ssl, "create_default_context", return_value=ctx), \
                mock.patch.object(sa.ssl, "get_default_verify_paths", return_value=mock.Mock(capath=capath)):
            self.assertIs(sa.tls_context(), ctx)
        return ctx.load_verify_locations

    def test_system_ca_used_only_when_python_has_none(self):
        self.context(0).assert_called_once_with(cafile=sa.SYSTEM_CA)
        self.context(100).assert_not_called()
        self.context(0, capath="/some/certs").assert_not_called()
        self.context(0, env={"SSL_CERT_FILE": "/my/ca.pem"}).assert_not_called()
        self.context(0, load_error=FileNotFoundError()).assert_called_once()

    def test_verification_stays_on(self):
        ctx = sa.Api("https://example.invalid").tls
        self.assertEqual(ctx.verify_mode, ssl.CERT_REQUIRED)
        self.assertTrue(ctx.check_hostname)

    def login_error(self, reason):
        api = sa.Api("https://example.invalid", retries=())
        with mock.patch.object(sa.urllib.request, "urlopen", side_effect=urllib.error.URLError(reason)):
            with self.assertRaises(sa.Fail) as cm:
                sa.Session(api, "sso.invalid", ACCESS_KEY).login(lambda url: self.fail("브라우저를 열면 안 됨"))
        return str(cm.exception)

    def test_connection_errors_do_not_blame_access_key(self):
        cert = self.login_error(ssl.SSLCertVerificationError(1, "certificate verify failed"))
        self.assertIn("서버 인증서를 검증하지 못했습니다", cert)
        net = self.login_error(socket.gaierror(8, "nodename nor servname provided"))
        self.assertIn("관리 서버에 연결할 수 없습니다", net)
        for m in (cert, net):
            self.assertNotIn("접속 키 확인 실패", m)


class PolicyTest(unittest.TestCase):
    def ctx(self, probe=None):
        return sa.AccessContext(probe or Probe(), None)

    def test_time_allow_window(self):
        tr = {"action": "allow", "conditions": {"weekdays": [{"weekday": "WED", "from": "09:00", "to": "18:00"}], "date_range": None}}
        wed10 = dt.datetime(2026, 12, 23, 10, 0)   # 수요일
        wed19 = dt.datetime(2026, 12, 23, 19, 0)
        self.assertEqual(sa.judge_time(tr, wed10)[0], False)
        v, labels, by_time = sa.judge_time(tr, wed19)
        self.assertEqual((v, labels, by_time), (True, ["weekdayTime"], True))

    def test_time_24_00_is_end_of_day(self):
        tr = {"action": "allow", "conditions": {"weekdays": [{"weekday": "WED", "from": "00:00", "to": "24:00"}], "date_range": None}}
        self.assertFalse(sa.judge_time(tr, dt.datetime(2026, 12, 23, 23, 59))[0])

    def test_server_time_nanoseconds(self):
        t = sa.parse_server_time("2026-12-23T10:00:00.123456789+09:00")
        self.assertEqual(t.astimezone(dt.timezone(dt.timedelta(hours=9))).hour, 10)

    def test_device_checks(self):
        ds = device_policy(firewall=True, screen_saver=True, screen_lock=True)
        ds["os_requirement"]["macos"]["min_version"] = {"os_build": 28, "name": "macOS", "version": "28"}
        ds["device_accounts"] = ["someone-else"]
        ds["media_control"] = {"allowed_nics": False, "allowed_usb": False}
        probe = Probe(fw=False, ss=False, locked=True, usb_list=[{"class": "Net", "name": "en7"}],
                      nic_list=[{"name": "en0", "status": "active"}, {"name": "en7", "status": "active"}])
        pol = {"policies": {"device_security": ds, "app_control": None, "time_region": None}, "mac_address": [],
               "global_policy": {"session_traffic": {}}}
        v = sa.violations(self.ctx(probe).check_all(pol, False, None))
        for m in ["기기계정명이 허용되지 않았습니다.", "허용된 OS 버전보다 낮습니다. (macOS 28 이상)",
                  "활성 방화벽이 없습니다.", "화면 보호기가 설정되어있지 않습니다.", "화면 잠금 상태입니다.",
                  "다수의 NIC가 활성 상태입니다. en0,en7", "USB 디스크 혹은 NIC가 연결 되어있습니다. en7"]:
            self.assertIn(m, v)

    def test_app_control_and_mac(self):
        ac = {"name": "a", "apps": [{"os_type": "macos", "process_name": "TeamViewer.app", "app_name": "TeamViewer", "mode": "block"},
                                    {"os_type": "macos", "process_name": "V3Agent", "app_name": "V3", "mode": "required"},
                                    {"os_type": "windows", "process_name": "x.exe", "app_name": "X", "mode": "required"}]}
        pol = {"policies": {"device_security": None, "app_control": ac, "time_region": None},
               "mac_address": ["11-22-33-44-55-66"], "global_policy": {"session_traffic": {"max_idle_enable": True, "max_idle_time": 5}}}
        v = sa.violations(self.ctx(Probe(procs=["teamviewer"], idle=301)).check_all(pol, False, None))
        self.assertEqual(sorted(v), sorted(["허용되지 않은 프로세스입니다. TeamViewer", "필수 어플리케이션이 미실행 중입니다. V3",
                                            "허용된 기기가 아닙니다. (MAC address)", "자리비움 시간이 초과되었습니다. (5분)"]))

    def test_no_policy_no_checks(self):
        pol = {"policies": {"device_security": None, "app_control": None, "time_region": None}, "mac_address": [],
               "global_policy": {"session_traffic": {}}}
        self.assertEqual(sa.violations(self.ctx(Probe(fw=False, ss="error")).check_all(pol, False, None)), [])

    def test_pkce_and_auth_text(self):
        v, c = sa.pkce()
        self.assertEqual(len(v), 56)
        self.assertTrue(v.isalnum())
        self.assertEqual(c, base64.urlsafe_b64encode(hashlib.sha256(v.encode()).digest()).decode().rstrip("="))
        self.assertEqual(sa.auth_text("k-12345678", "u", "t"), "k-12345678:u\n" + hashlib.sha256(b"t").hexdigest())

    def test_ps_classification(self):
        self.assertEqual(sa.LIBEXEC + "/openvpn", "/usr/local/libexec/secure-access/bin/openvpn")
        # naver-vpn 의 'pkill -f vpn/openvpn' 패턴과 겹치지 않는 경로
        self.assertNotIn("vpn/openvpn", sa.LIBEXEC + "/openvpn")


class WatchTest(unittest.TestCase):
    """감시 프로세스의 자동 끊기 — 가짜 관리 서버, 가짜 openvpn(살아 있음/죽음)."""

    def setUp(self):
        self.fake = Fake()
        self.srv = make_server(self.fake)
        self.probe = Probe()
        self.alive, self.notes, self.spawned, self.bytes = True, [], [], 0
        shutil.rmtree(sa.CONF_DIR, ignore_errors=True)
        sa.write_private(sa.CONF, 'REGION="capital"\nACCESS_KEY="%s"\nBASE_URL="http://127.0.0.1:%d"\n'
                         % (ACCESS_KEY, self.srv.server_address[1]))
        self.ovpn_log("Initialization Sequence Completed")
        self.ticks = 0
        for name, val in {"TICK": 0.001, "POLICY_INTERVAL": 0, "MacProbe": lambda: self.probe, "notify": self.notes.append,
                          "cli_pid": self.pid, "stop_cli": self.stop, "mgmt_bytes": lambda: self.bytes, "mgmt_state": lambda: None,
                          "sudo_cleanup": lambda: None, "start_background": lambda c, p: self.spawned.append((c, p))}.items():
            m = mock.patch.object(sa, name, val)
            m.start()
            self.addCleanup(m.stop)

    def tearDown(self):
        self.srv.shutdown()
        self.srv.server_close()
        os.remove(sa.OVPN_LOG)
        shutil.rmtree(sa.CONF_DIR, ignore_errors=True)

    def ovpn_log(self, *lines):
        with open(sa.OVPN_LOG, "w", encoding="utf-8") as f:
            f.write("".join("2026-12-23 10:00:00 %s\n" % l for l in lines))

    def pid(self):
        self.ticks += 1
        if self.ticks > 500:
            raise AssertionError("감시가 끊지 않음")
        return 4242 if self.alive else None

    def stop(self, **_kw):
        self.alive = False
        self.ovpn_log("SIGTERM[hard,] received, process exiting")
        return True

    def watch(self, ago=3600, **extra):
        payload = dict({"access_key": ACCESS_KEY, "tid": "tid-1", "cid": "cid-1", "token": TOKEN, "user_id": USER_ID,
                        "source": self.fake.sources[0], "policy": self.fake.policy, "started": int(time.time()) - ago}, **extra)
        with mock.patch.object(sa.sys, "stdin", io.StringIO(json.dumps(payload))):
            self.assertEqual(sa.cmd_watch([]), 0)
        self.assertEqual(self.fake.revoked, 1)              # 어떤 이유로 끊겨도 토큰은 폐기
        self.assertFalse(os.path.exists(sa.SESSION))
        with open(sa.WATCH_LOG, encoding="utf-8") as f:
            return f.read()

    def assert_cut(self, reason, log):
        self.assertIn("연결 종료: " + reason, log)
        self.assertFalse(self.alive)
        self.assertEqual(self.spawned, [])                  # 정책으로 끊긴 것은 다시 연결하지 않음
        self.assertTrue(any(reason in n for n in self.notes), self.notes)

    def test_violation_is_reported_and_cut(self):
        self.fake.policy["policies"]["device_security"] = device_policy(firewall=True)
        self.probe.fw = False
        self.assert_cut("정책 위반: 활성 방화벽이 없습니다.", self.watch())
        self.assertEqual(len(self.fake.fail_reports), 1)

    def test_session_time_limit(self):
        self.fake.policy["global_policy"]["session_traffic"] = {"max_session_enable": True, "max_session_time": 30}
        self.assert_cut("최대 세션 시간 초과", self.watch())
        self.assertEqual(self.fake.fail_reports, [])

    def test_traffic_limit(self):
        self.fake.policy["global_policy"]["session_traffic"] = {"traffic_enable": True, "traffic_data": 1, "traffic_data_type": 2}
        self.bytes = 1024 * 1024 + 1025
        self.assert_cut("트래픽 한도 초과", self.watch())
        self.assertEqual(self.fake.fail_reports, [])

    def test_user_limit_reports_nothing(self):
        self.assert_cut("지정한 2분이 지남", self.watch(ago=121, limit_min=2))
        self.assertEqual(self.fake.fail_reports, [])

    def test_lost_connection_opens_login(self):
        self.alive = False
        self.ovpn_log("Connection reset", "SIGTERM[soft,remote-exit] received, process exiting")
        self.watch()
        self.assertEqual([c for c, _ in self.spawned], ["_reconnect"])
        self.assertNotIn(TOKEN, json.dumps(self.spawned))
        self.assertIn("로그인 화면", self.notes[-1])

    def test_short_session_or_off_only_notifies(self):
        self.alive = False
        self.watch(ago=60)
        self.assertEqual((self.spawned, len(self.notes)), ([], 1))
        self.fake.revoked = 0
        sa.update_config({"RECONNECT": "off"})
        self.watch()
        self.assertEqual((self.spawned, len(self.notes)), ([], 2))

    def test_down_is_not_a_lost_connection(self):
        self.alive = False
        sa.write_private(sa.DOWN_MARK, "")
        self.assertIn("(직접 끊음)", self.watch())
        os.remove(sa.DOWN_MARK)
        self.fake.revoked = 0
        self.ovpn_log("SIGTERM[hard,] received, process exiting")   # 래퍼 --down, 시스템 종료
        self.watch()
        self.assertEqual((self.spawned, self.notes), ([], []))

    def test_watch_stops_when_ovpn_pid_replaced_and_keeps_new_session(self):
        cleaned = []
        with mock.patch.object(sa, "sudo_cleanup", lambda: cleaned.append(1)):
            # 감시하던 openvpn(4242) 대신 새 세션(9999)이 이미 시작된 상황
            calls = [0]
            def replaced_pid():
                calls[0] += 1
                if calls[0] == 1:
                    # 새 감시가 이미 SESSION 을 덮어쓴 상태를 흉내 낸다
                    sa.save_session({"watch_pid": 999999, "target": "새대상"})
                return 9999
            with mock.patch.object(sa, "cli_pid", replaced_pid):
                payload = {"access_key": ACCESS_KEY, "tid": "tid-1", "cid": "cid-1", "token": TOKEN,
                           "user_id": USER_ID, "source": self.fake.sources[0], "policy": self.fake.policy,
                           "started": int(time.time()) - 3600, "ovpn_pid": 4242}
                with mock.patch.object(sa.sys, "stdin", io.StringIO(json.dumps(payload))):
                    self.assertEqual(sa.cmd_watch([]), 0)
        self.assertEqual(self.fake.revoked, 1)
        self.assertEqual(cleaned, [])                          # 새 세션의 root 파일은 건드리지 않음
        self.assertEqual(sa.read_session()["watch_pid"], 999999)   # 새 session.json 유지
        self.assertEqual((self.spawned, self.notes), ([], []))

    def test_watch_handles_sigterm_gracefully(self):
        def trigger_term():
            os.kill(os.getpid(), signal.SIGTERM)
            return 4242
        with mock.patch.object(sa, "cli_pid", trigger_term):
            log = self.watch()
        self.assertIn("(직접 끊음)", log)
        self.assertEqual((self.spawned, self.notes), ([], []))

    def test_watch_log_rotation_and_mode(self):
        sa.wlog("a" * 100)
        self.assertEqual(stat.S_IMODE(os.stat(sa.WATCH_LOG).st_mode), 0o600)
        sa.rotate_watch_log(max_bytes=10)
        self.assertTrue(os.path.exists(sa.WATCH_LOG + ".1"))
        self.assertFalse(os.path.exists(sa.WATCH_LOG))
        sa.wlog("fresh")
        self.assertEqual(stat.S_IMODE(os.stat(sa.WATCH_LOG).st_mode), 0o600)


class ReconnectTest(unittest.TestCase):
    def setUp(self):
        shutil.rmtree(sa.CONF_DIR, ignore_errors=True)
        self.notes, self.ups, self.running, self.reach = [], [], [], True
        old = signal.getsignal(signal.SIGTERM)
        self.addCleanup(signal.signal, signal.SIGTERM, old)
        self.addCleanup(shutil.rmtree, sa.CONF_DIR, True)
        for name, val in {"TICK": 0.001, "RECONNECT_WAIT": 0.05, "notify": self.notes.append, "ps_openvpn": lambda: self.running,
                          "server_reachable": lambda b: self.reach, "cli_pid": lambda: None}.items():
            m = mock.patch.object(sa, name, val)
            m.start()
            self.addCleanup(m.stop)

    def run_it(self, probe, up=None, policy=None):
        with mock.patch.object(sa.sys, "stdin", io.StringIO(json.dumps(policy or Fake().policy))):
            rc = sa.cmd_reconnect([], probe=probe, up=up or self.ups.append)
        self.assertFalse(os.path.exists(sa.RECONNECT_PID))
        return rc

    def test_connects_when_user_is_here(self):
        self.assertEqual(self.run_it(Probe()), 0)
        self.assertEqual(len(self.ups), 1)

    def test_waits_while_locked_away_or_offline(self):
        for probe, reach in ((Probe(locked=True), True), (Probe(idle=600), True), (Probe(), False)):
            self.reach = reach
            self.assertEqual(self.run_it(probe), 1)
        self.assertEqual(self.ups, [])

    def test_gives_way_to_existing_connection(self):
        self.running = [(1, "app", "x")]
        self.assertEqual(self.run_it(Probe()), 0)
        self.assertEqual((self.ups, self.notes), ([], []))

    def test_known_violation_stops_before_login(self):
        pol = Fake().policy
        pol["policies"]["device_security"] = device_policy(firewall=True)
        self.assertEqual(self.run_it(Probe(fw=False), policy=pol), 1)
        self.assertEqual(self.ups, [])
        self.assertIn("방화벽", self.notes[-1])
        self.assertEqual(self.run_it(Probe(), policy=pol), 0)

    def test_cancel_and_failure(self):
        self.assertEqual(self.run_it(Probe(), up=lambda a: os.kill(os.getpid(), signal.SIGTERM) or time.sleep(1)), 0)

        def fail(_a):
            raise sa.Fail("로그인 안 함")
        self.assertEqual(self.run_it(Probe(), up=fail), 1)
        self.assertIn("로그인 안 함", self.notes[-1])

    def test_cancel_real_process_only(self):
        sa.write_private(sa.RECONNECT_PID, str(os.getppid()))       # 번호만 같은 다른 프로세스
        self.assertFalse(sa.cancel_reconnect())
        p = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(30)", "_reconnect"])
        sa.write_private(sa.RECONNECT_PID, str(p.pid))
        threading.Thread(target=p.wait, daemon=True).start()
        self.assertTrue(sa.cancel_reconnect())
        self.assertEqual(p.wait(5), -signal.SIGTERM)


class ReportTest(unittest.TestCase):
    """report — 문제 신고에 붙일 출력에 식별 정보가 남지 않고, 원인을 알 줄은 남는지."""
    WATCH = """[2026-12-23 10:00:00] 감시 시작 (대상 옛 대상, (본사), 사용자 gc******)
[2026-12-23 10:01:00] 정책 조회 실패(이전 정책 유지): <urlopen error [Errno 61] https://kr.gov.ncloudsa.com/x?t=1>
[2026-12-23 10:02:00] 연결 종료: 정책 위반: USB 디스크 혹은 NIC가 연결 되어있습니다. 길동의 iPhone / 활성 방화벽이 없습니다.
  File "/Users/gildong/x/bin/secure-access", line 9, in f
ssl.SSLError: bad cert for db.corp.example에서 실패
"""
    OVPN = """2026-12-23 10:00:00 us=1 OpenVPN 2.7.5 aarch64-apple-darwin
2026-12-23 10:00:00 us=1   remote_error = 'secret.example.com'
2026-12-23 10:00:01 us=1 TCP: connect to [AF_INET]203.0.113.7:443 failed: Connection refused
2026-12-23 10:00:01 us=1 write UDPv6: Can't assign: error fe80::1c2d:3eff:fe4f:5a6b 2001:db8:0:1:2:3:4:5
2026-12-23 10:00:01 us=1 WARNING: hwaddr a1:b2:c3:d4:e5:f6 user kim@corp.example.com
2026-12-23 10:00:02 us=1 VERIFY ERROR: depth=0, error=expired: C=KR, O=Some Corp, CN=vpn gw 1
2026-12-23 10:00:03 us=1 PUSH: Received control message: 'PUSH_REPLY,route 10.9.8.0 timeout'
2026-12-23 10:00:04 us=1 AUTH_FAILED,test-key-01:gcuser01 0123456789abcdef0123456789abcdef
2026-12-23 10:00:05 us=1 Data Channel: cipher 'AES-256-GCM'
"""

    def setUp(self):
        shutil.rmtree(sa.CONF_DIR, ignore_errors=True)
        sa.write_private(sa.CONF, 'REGION="capital"\nACCESS_KEY="%s"\nTARGET="vpc:tgt-77"\nTARGET_NAME="운영망"\n' % ACCESS_KEY)
        sa.write_private(sa.AUTH, sa.auth_text(ACCESS_KEY, USER_ID, TOKEN))
        for path, text in ((sa.WATCH_LOG, self.WATCH + "운영망에 연결, tgt-77\n"), (sa.OVPN_LOG, self.OVPN)):
            with open(path, "w", encoding="utf-8") as f:
                f.write(text)

    def tearDown(self):
        sa.remove_conn_files()
        os.remove(sa.OVPN_LOG)
        shutil.rmtree(sa.CONF_DIR, ignore_errors=True)

    def report(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(sa.cmd_report([], probe=Probe()), 0)
        return out.getvalue()

    def test_hides_identifying_values(self):
        out = self.report()
        for secret in (ACCESS_KEY, USER_ID, "운영망", "tgt-77", "옛 대상", "본사", "gc***", "길동", "gildong", "ncloudsa",
                       "corp", "Corp", "vpn gw", "example", "203.0.113.7", "fe80", "2001:db8", "a1:b2", "10.9.8", "0123456789abcdef",
                       hashlib.sha256(TOKEN.encode()).hexdigest()):
            self.assertNotIn(secret, out)

    def test_keeps_what_explains_the_problem(self):
        out = self.report()
        for useful in ("secure-access: " + sa.VERSION, "2026-12-23 10:00:01", "10:02:00", "Connection refused", "VERIFY ERROR", "error=expired",
                       "AUTH_FAILED", "ssl.SSLError", "활성 방화벽이 없습니다.", "OpenVPN 2.7.5", "지역: capital", "bin/secure-access"):
            self.assertIn(useful, out)
        self.assertNotIn("Data Channel", out)

    def test_works_without_config_or_logs(self):
        self.tearDown()
        try:
            self.assertIn("설정 파일: 아니오", self.report())
        finally:
            self.setUp()

    def test_hides_user_id_even_without_auth_file(self):
        os.remove(sa.AUTH)
        out = self.report()
        self.assertNotIn(USER_ID, out)
        self.assertNotIn(ACCESS_KEY, out)
        self.assertIn("AUTH_FAILED", out)


class NotifyAndUxTest(unittest.TestCase):
    def setUp(self):
        shutil.rmtree(sa.CONF_DIR, ignore_errors=True)
        sa.write_private(sa.CONF, 'REGION="capital"\nACCESS_KEY="%s"\n' % ACCESS_KEY)

    def tearDown(self):
        for p in (sa.OVPN_LOG, sa.WATCH_LOG, sa.WATCH_LOG + ".1"):
            try:
                os.remove(p)
            except FileNotFoundError:
                pass
        shutil.rmtree(sa.CONF_DIR, ignore_errors=True)

    def test_notify_passes_korean_via_argv_and_applescript_accepts_it(self):
        msg = '최대 세션 시간이 1분 남았습니다. "주의"\n줄바꿈'
        with mock.patch.object(sa.subprocess, "run") as m:
            sa.notify(msg)
        args = m.call_args[0][0]
        self.assertEqual(args[0], "/usr/bin/osascript")
        self.assertEqual(args[-2:], ["--", msg])
        # 실제 osascript 가 같은 on run argv 패턴으로 한글·따옴표·개행을 오류 없이 처리하는지 확인
        if os.path.exists("/usr/bin/osascript"):
            p = subprocess.run(["/usr/bin/osascript", "-e", "on run argv", "-e", "return item 1 of argv",
                                "-e", "end run", "--", msg], capture_output=True, text=True)
            self.assertEqual(p.returncode, 0, p.stderr)
            self.assertEqual(p.stdout.strip(), msg.strip())

    def test_status_shows_usage_and_handles_vanished_session(self):
        now = int(time.time())
        sa.save_session({"watch_pid": os.getpid(), "target": "개발망", "target_kind": "개인",
                         "started": now - 600, "session_limit_sec": 3600, "traffic_limit_kb": 102400,
                         "last_check": "10:00:00", "last_result": "정상"})
        out = io.StringIO()
        with contextlib.redirect_stdout(out), \
                mock.patch.object(sa, "ps_openvpn", lambda: [(4242, "cli", "x")]), \
                mock.patch.object(sa, "cli_pid", lambda: 4242), \
                mock.patch.object(sa, "mgmt_state", lambda: ("CONNECTED", "10.0.0.2", "1.2.3.4", now - 600)), \
                mock.patch.object(sa, "mgmt_bytes", lambda: 10 * 1024 * 1024):
            self.assertEqual(sa.cmd_status([]), 0)
        s = out.getvalue()
        self.assertIn("남은 시간", s)
        self.assertIn("트래픽 10.0MB / 100.0MB", s)
        # watcher_pid 확인 직후 session.json 이 사라져도 크래시하지 않음
        out2 = io.StringIO()
        with contextlib.redirect_stdout(out2), \
                mock.patch.object(sa, "ps_openvpn", lambda: [(4242, "cli", "x")]), \
                mock.patch.object(sa, "cli_pid", lambda: 4242), \
                mock.patch.object(sa, "mgmt_state", lambda: ("CONNECTED", "10.0.0.2", "1.2.3.4", now - 600)), \
                mock.patch.object(sa, "watcher_pid", lambda: 12345), \
                mock.patch.object(sa, "read_session", lambda: None):
            self.assertEqual(sa.cmd_status([]), 0)
        self.assertIn("감시 프로세스 없음", out2.getvalue())

    def test_logs_command_filters_and_validates(self):
        sa.wlog("watch line 1")
        sa.wlog("watch line 2")
        with open(sa.OVPN_LOG, "w", encoding="utf-8") as f:
            f.write("ovpn line 1\novpn line 2\n")
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(sa.cmd_logs(["watch", "-n", "1"]), 0)
        self.assertIn("watch line 2", out.getvalue())
        self.assertNotIn("watch line 1", out.getvalue())
        self.assertNotIn("ovpn line", out.getvalue())
        out2 = io.StringIO()
        with contextlib.redirect_stdout(out2):
            self.assertEqual(sa.cmd_logs(["openvpn", "-n", "1"]), 0)
        self.assertIn("ovpn line 2", out2.getvalue())
        self.assertNotIn("watch line", out2.getvalue())
        with self.assertRaises(sa.Fail):
            sa.cmd_logs(["-n", "0"])
        with self.assertRaises(sa.Fail):
            sa.cmd_logs(["--unknown"])

    def test_check_shows_fix_hints(self):
        out = io.StringIO()
        probe = Probe(fw=False, ss="error",
                      nic_list=[{"name": "en0", "status": "active"}, {"name": "en7", "status": "active"}])
        with contextlib.redirect_stdout(out):
            self.assertEqual(sa.cmd_check([], probe=probe), 0)
        s = out.getvalue()
        self.assertIn("방화벽을 켜세요", s)
        self.assertIn("com.apple.screensaver idleTime", s)
        self.assertIn("네트워크 인터페이스", s)

    def test_setup_saves_reconnect_option(self):
        answers = iter(["capital", ACCESS_KEY, "", "off"])
        out = io.StringIO()
        with contextlib.redirect_stdout(out), mock.patch("builtins.input", lambda *_: next(answers)):
            self.assertEqual(sa.cmd_setup([]), 0)
        self.assertEqual(sa.load_config()["RECONNECT"], "off")


class Tls13Test(unittest.TestCase):
    """관리 서버는 TLS 1.3 만 받는다 — 지원하지 않는 Python 이면 이유를 알려 준다."""

    def run_main(self, argv):
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            rc = sa.main(argv)
        return rc, err.getvalue()

    def test_connect_commands_stop_early_without_tls13(self):
        with mock.patch.object(sa, "tls13_missing", return_value=True):
            for cmd in ("up", "select", "setup"):
                rc, out = self.run_main([cmd])
                self.assertEqual(rc, 1, cmd)
                self.assertIn("TLS 1.3", out)

    def test_other_commands_unaffected(self):
        with mock.patch.object(sa, "tls13_missing", return_value=True):
            rc, _ = self.run_main(["--version"])
        self.assertEqual(rc, 0)

    def test_protocol_version_alert_explained(self):
        err = sa.ApiError(None, None, "/x", unreachable=True,
                          reason="[SSL: TLSV1_ALERT_PROTOCOL_VERSION] tlsv1 alert protocol version")
        s = sa.Session.__new__(sa.Session)
        s.access_key = "k"
        s.api = mock.Mock(call=mock.Mock(side_effect=err))
        with self.assertRaises(sa.Fail) as cm:
            s.login(False)
        self.assertIn("TLS 1.3", str(cm.exception))


if __name__ == "__main__":
    unittest.main()
