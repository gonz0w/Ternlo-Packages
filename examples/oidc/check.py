"""Run only with the approved private inputs described in README.md."""
import hashlib
import json
import os
from pathlib import Path
import secrets
import signal
import socket
import ssl
import subprocess
import tempfile
import time
from contextlib import contextmanager
from html.parser import HTMLParser
from http.cookiejar import CookieJar
from urllib.error import HTTPError, URLError
from urllib.parse import parse_qs, urlencode, urlsplit
from urllib.request import (HTTPSHandler, HTTPRedirectHandler, HTTPCookieProcessor,
                            ProxyHandler, build_opener)

WORK = Path(".work/oidc8").resolve()
HERE = Path(__file__).resolve().parent
CALLBACK = "https://127.0.0.1:1/callback"
PREFIX = "/realms/fixture"
OIDC = PREFIX + "/protocol/openid-connect/"
LIMIT = 256 * 1024


def require(condition):
    if not condition:
        raise ValueError()


def realm(password):
    return dict(realm="fixture", enabled=True, sslRequired="all", accessTokenLifespan=8,
                users=[dict(id="903e2673-f290-4417-8713-fdb9916825ab",
                            username="sample", email="sample@example.invalid",
                            firstName="Sample", lastName="User", enabled=True,
                            emailVerified=True, credentials=[
                                dict(type="password", value=password, temporary=False)])],
                clients=[dict(clientId="packages", publicClient=True,
                              redirectUris=[CALLBACK], standardFlowEnabled=True,
                              directAccessGrantsEnabled=False,
                              attributes={"pkce.code.challenge.method": "S256"})])


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


class Form(HTMLParser):
    def __init__(self):
        super().__init__()
        self.actions = []

    def handle_starttag(self, tag, attrs):
        fields = dict(attrs)
        if tag == "form" and fields.get("id") == "kc-form-login":
            self.actions.append(fields["action"])


class Driver:
    def __init__(self, origin, cert):
        self.origin = origin
        self.issuer = origin + PREFIX
        context = ssl.create_default_context(cafile=cert)
        self.http = build_opener(ProxyHandler({}), HTTPSHandler(context=context),
                                 HTTPCookieProcessor(CookieJar()), NoRedirect())

    def fetch(self, path, data=None, mime="application/json"):
        with self.http.open(self.origin + path, data, timeout=5) as reply:
            require(reply.status == 200 and reply.headers.get_content_type() == mime)
            body = reply.read(LIMIT + 1)
            require(len(body) <= LIMIT)
            return body

    def prepare(self, provider):
        for _ in range(100):
            require(provider.poll() is None)
            try:
                meta = json.loads(self.fetch(PREFIX + "/.well-known/openid-configuration"))
                break
            except (URLError, TimeoutError):
                time.sleep(0.5)
        else:
            raise TimeoutError()
        require(meta["issuer"] == self.issuer)
        for key, path in [("authorization_endpoint", "auth"), ("token_endpoint", "token"),
                          ("jwks_uri", "certs")]:
            require(meta[key] == self.origin + OIDC + path)
        require("S256" in meta["code_challenge_methods_supported"])
        require("RS256" in meta["id_token_signing_alg_values_supported"])
        keys = json.loads(self.fetch(OIDC + "certs"))["keys"]
        signing = [k for k in keys if k["use"] == "sig" and k["alg"] == "RS256"
                   and k["kty"] == "RSA"]
        require(signing)
        return dict(issuer=self.issuer, keys=dict(keys=signing))

    def login(self, url, password):
        require(url.startswith(self.origin + OIDC + "auth?"))
        params = parse_qs(urlsplit(url).query)
        require(params["redirect_uri"] == [CALLBACK] and params["client_id"] == ["packages"])
        require(params["response_type"] == ["code"] and params["code_challenge_method"] == ["S256"])
        require(all(params[k] for k in ("state", "nonce", "code_challenge")))
        form = Form()
        form.feed(self.fetch(url[len(self.origin):], mime="text/html").decode())
        action, = form.actions
        require(action.startswith(self.issuer + "/login-actions/authenticate?"))
        data = urlencode(dict(username="sample", password=password)).encode()
        try:
            self.fetch(action[len(self.origin):], data, "text/html")
        except HTTPError as exc:
            with exc:
                location = exc.headers["Location"]
                require(exc.code == 302 and location.startswith(CALLBACK + "?"))
                require(len(location) <= 8192 and "#" not in location)
                return urlsplit(location).query
        raise ValueError()


@contextmanager
def child(args, **options):
    with subprocess.Popen(args, start_new_session=True, **options) as proc:
        try:
            yield proc
        finally:
            if proc.poll() is None:
                os.killpg(proc.pid, signal.SIGTERM)
                try:
                    proc.wait(timeout=15)
                except subprocess.TimeoutExpired:
                    os.killpg(proc.pid, signal.SIGKILL)
                    proc.wait()


def client_command():
    binding = Path(os.environ["TERNLO_ROOT"]) / "compiler/ops/hosts/session_primitives.exs"
    require(hashlib.sha256(binding.read_bytes()).hexdigest() ==
            "a866995f748bbfd5c0a7551d4e6d1f90379b24cf064a8bdd218ab2d4be4b6a30")
    output = Path(os.environ["ACCESS_OUT"]).resolve()
    cli = Path(os.environ["TERNLO_ROOT"]) / "compiler/bin/ternlo"
    require(hashlib.sha256(Path("examples/access/ternlo.lock").read_bytes()).hexdigest() ==
            "36c5eead0c975c82de7deaa00409f7a6387fdf2af9bb134db4b2a1157f69c99c")
    subprocess.run([cli, "pkg", "verify", "examples/access"], check=True)
    subprocess.run([cli, "verify", "examples/access", output], check=True)
    for name in ("mix.exs", "mix.lock"):
        require((WORK / name).read_bytes() == (HERE / name).read_bytes())
    args = ["elixir"]
    for dep in ("oidcc", "jose", "telemetry", "telemetry_registry"):
        args.extend(["-pa", WORK / "_build/prod/lib" / dep / "ebin"])
    return args + ["-pa", output, "-r", binding,
                   "-r", Path("packages/sessions/session_host.exs").resolve(), HERE / "check.exs"]


def send(proc, value):
    proc.stdin.write(json.dumps(value).encode() + b"\n")
    proc.stdin.flush()


def receive(proc, name):
    frame = json.loads(proc.stdout.readline(LIMIT))
    if "failed" in frame:
        for line in frame["failed"]:
            if isinstance(line, int):
                print("Client failed at check.exs line", line)
    return frame[name]


def run(tmp):
    args = client_command()
    require(WORK.stat().st_mode & 0o077 == 0)
    java_archive = WORK / "java.tar.gz"
    require(hashlib.sha256(java_archive.read_bytes()).hexdigest() ==
            "848feb1906c7de79de4f8391636042193fbd46eff86e26299506c4656f62c260")
    env = dict(PATH=os.environ["PATH"], HOME=str(tmp), TMPDIR=str(tmp), LANG="en_US.UTF-8")
    cert, key = tmp / "cert.pem", tmp / "key.pem"
    subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes",
                    "-keyout", key, "-out", cert, "-days", "1", "-subj", "/CN=localhost",
                    "-addext", "subjectAltName=IP:127.0.0.1"], check=True, env=env,
                   stderr=subprocess.DEVNULL)
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    origin = f"https://127.0.0.1:{port}"
    driver = Driver(origin, cert)
    archive = WORK / "keycloak.tar.gz"
    require(hashlib.sha256(archive.read_bytes()).hexdigest() ==
            "2668ac3b86df262d3ee1356ab90610606d2648ef7f0cce7b718d62be52e9f9cd")
    subprocess.run(["tar", "-xzf", archive, "-C", tmp], check=True, env=env)
    kc = tmp / "keycloak-26.8.4"
    imports = kc / "data/import"
    imports.mkdir(parents=True)
    password = secrets.token_urlsafe(32)
    (imports / "fixture-realm.json").write_text(json.dumps(realm(password)))
    command = [kc / "bin/kc.sh", "start", "--import-realm", "--db=dev-mem",
               "--cache=local", "--http-host=127.0.0.1", "--http-enabled=false",
               f"--https-port={port}", f"--hostname={origin}",
               f"--https-certificate-file={cert}", f"--https-certificate-key-file={key}"]
    subprocess.run(["tar", "-xzf", java_archive, "-C", tmp], check=True, env=env)
    java = tmp / "jdk-21.0.13.1+2-jre/Contents/Home"
    opts = f"-XX:ActiveProcessorCount=2 -Xmx512m -Djava.io.tmpdir={tmp}"
    print("Starting temporary provider", flush=True)
    with child(command, cwd=tmp, env=dict(env, JAVA_HOME=str(java), JAVA_OPTS_APPEND=opts),
               stdout=subprocess.DEVNULL, stderr=subprocess.STDOUT) as provider:
        metadata = driver.prepare(provider)
        print("Verified metadata and signing keys", flush=True)
        with child(args, cwd=tmp, env=env, stdin=subprocess.PIPE,
                   stdout=subprocess.PIPE, stderr=subprocess.DEVNULL) as client:
            send(client, metadata)
            send(client, driver.login(receive(client, "authorize"), password))
            print("Received synthetic callback", flush=True)
            body = receive(client, "exchange").encode()
            require(parse_qs(body)[b"code_verifier"])
            send(client, json.loads(driver.fetch(OIDC + "token", body)))
            require(receive(client, "done") is True and client.wait(timeout=5) == 0)


def timeout(*_):
    raise TimeoutError()


if __name__ == "__main__":
    os.umask(0o077)
    signal.signal(signal.SIGALRM, timeout)
    signal.signal(signal.SIGTERM, timeout)
    signal.alarm(120)
    try:
        with tempfile.TemporaryDirectory(dir=WORK) as directory:
            run(Path(directory))
    except Exception as exc:
        # Never dump URLs, headers, form contents, claims or child diagnostics.
        trace = exc.__traceback__
        while trace:
            if trace.tb_frame.f_code.co_filename == __file__:
                print("Fixture failed at check.py line", trace.tb_lineno)
            trace = trace.tb_next
        raise SystemExit("Local OIDC check failed") from None
    print("PASS callback, token validation, identity, rotation and local logout")
