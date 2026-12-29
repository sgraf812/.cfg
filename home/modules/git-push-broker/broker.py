r"""Forwards one git push from stdin/stdout to GitHub if the policy allows it.

The client sends "OWNER/REPO\n" and then speaks the git-receive-pack protocol.
The policy is a JSON file, see git-push-broker.nix.
"""

import base64
import fnmatch
import http.client
import json
import os
import re
import sys
import urllib.parse

REPO = re.compile(r"([A-Za-z0-9-]+)/(?!\.\.?$)[A-Za-z0-9._-]+")
COMMAND = re.compile(rb"([0-9a-f]{40,64}) ([0-9a-f]{40,64}) ([^\0\n]+)")
SHALLOW = re.compile(rb"shallow [0-9a-f]{40,64}\n?")
CHUNK = 1 << 16
MAX_COMMANDS = 1000

client_in = sys.stdin.buffer
client_out = sys.stdout.buffer


class Refused(Exception):
    pass


def log(message):
    print(ascii(message)[1:-1], file=sys.stderr, flush=True)


def pkt(data):
    return b"%04x" % (len(data) + 4) + data


def send(data):
    client_out.write(data)
    client_out.flush()


def read_exact(n):
    data = client_in.read(n)
    if len(data) != n:
        raise EOFError("the client closed the connection")
    return data


def read_commands():
    """Returns the bytes of the command list, its (new, ref) pairs, and the
    capabilities."""
    raw, commands, caps = b"", [], b""
    while True:
        header = read_exact(4)
        raw += header
        if header == b"0000":
            return raw, commands, caps.split()
        if not re.fullmatch(rb"[0-9a-f]{4}", header) or int(header, 16) <= 4:
            raise Refused("malformed push")
        line = read_exact(int(header, 16) - 4)
        raw += line
        if not commands and SHALLOW.fullmatch(line):
            continue
        if not commands:
            line, _, caps = line.partition(b"\0")
        match = COMMAND.fullmatch(line.removesuffix(b"\n"))
        if not match or len(commands) == MAX_COMMANDS:
            raise Refused("unsupported push command")
        commands.append((match[2], match[3]))


def branch_globs(policy, repo):
    return [glob for pattern, globs in policy["repos"].items()
            if fnmatch.fnmatchcase(repo, pattern) for glob in globs]


def refusal(new, ref, globs):
    if not ref.startswith(b"refs/heads/"):
        return "the push broker accepts only branches"
    if not new.strip(b"0"):
        return "the push broker accepts no deletions"
    branch = ref.removeprefix(b"refs/heads/").decode(errors="replace")
    if not any(fnmatch.fnmatchcase(branch, glob) for glob in globs):
        return "the push broker accepts only " + ", ".join(globs)
    return None


def report_refusal(commands, reasons, caps):
    # The client reads the report after it sent the pack. A push that only
    # deletes has no pack.
    if any(new.strip(b"0") for new, _ in commands):
        while client_in.read(CHUNK):
            pass
    report = pkt(b"unpack ok\n")
    for (_, ref), reason in zip(commands, reasons):
        reason = reason or "another branch of this push is refused"
        report += pkt(b"ng " + ref + b" " + reason.encode() + b"\n")
    report += b"0000"
    if b"side-band-64k" in caps:
        size = 60000
        parts = [report[i:i + size] for i in range(0, len(report), size)]
        report = b"".join(pkt(b"\1" + part) for part in parts) + b"0000"
    send(report)


def body(raw):
    yield raw
    while data := client_in.read1(CHUNK):
        yield data


class GitHub:
    def __init__(self, policy, repo):
        self.policy = policy
        self.repo = repo
        owner = repo.partition("/")[0]
        with open(os.path.join(policy["tokenDir"], owner)) as f:
            token = f.read().strip()
        login = base64.b64encode(f"x-access-token:{token}".encode()).decode()
        self.headers = {
            "Authorization": f"Basic {login}",
            "User-Agent": "git-push-broker",
        }

    def request(self, method, base, path, headers={}, **kwargs):
        url = urllib.parse.urlsplit(base)
        connection = {
            "https": http.client.HTTPSConnection,
            "http": http.client.HTTPConnection,
        }[url.scheme](url.netloc, timeout=600)
        connection.request(
            method, url.path + path, headers=self.headers | headers, **kwargs)
        return connection.getresponse()

    def git_request(self, method, path, **kwargs):
        response = self.request(
            method, self.policy["url"], f"/{self.repo}.git{path}", **kwargs)
        if response.status != 200:
            raise Refused(f"GitHub answers HTTP {response.status}")
        return response

    def current_name(self):
        """The name of the repository. GitHub also serves a repository under
        its former names."""
        path = f"/repos/{self.repo}"
        for _ in range(3):
            response = self.request("GET", self.policy["apiUrl"], path)
            if response.status == 200:
                return json.load(response)["full_name"]
            if response.status != 301:
                break
            path = urllib.parse.urlsplit(response.headers["Location"]).path
        raise Refused(f"the GitHub API answers HTTP {response.status}")

    def advertisement(self):
        data = self.git_request(
            "GET", "/info/refs?service=git-receive-pack").read()
        prefix = pkt(b"# service=git-receive-pack\n") + b"0000"
        if not data.startswith(prefix):
            raise Refused("GitHub sends an unknown answer")
        return data.removeprefix(prefix)

    def receive_pack(self, raw):
        return self.git_request(
            "POST", "/git-receive-pack", body=body(raw), encode_chunked=True,
            headers={
                "Content-Type": "application/x-git-receive-pack-request",
                "Accept": "application/x-git-receive-pack-result",
                "Transfer-Encoding": "chunked",
            })


def main():
    with open(sys.argv[1]) as f:
        policy = json.load(f)

    repo = client_in.readline(300).decode(errors="replace")
    repo = repo.removesuffix("\n").removesuffix("/").removesuffix(".git")
    try:
        globs = REPO.fullmatch(repo) and branch_globs(policy, repo)
        if not globs:
            raise Refused("the push broker does not accept this repository")
        github = GitHub(policy, repo)
        # The globs apply to the current name.
        if (name := github.current_name()) != repo:
            raise Refused(f"this repository is {name}, change the remote")
        send(github.advertisement())
    except (Refused, OSError, http.client.HTTPException) as e:
        log(f"{repo}: {e}")
        send(pkt(f"ERR {e}".encode()))
        return

    raw, commands, caps = read_commands()
    if not commands:
        return
    names = ", ".join(ref.decode(errors="replace") for _, ref in commands)
    reasons = [refusal(new, ref, globs) for new, ref in commands]
    if any(reasons):
        log(f"{repo}: refused {names}")
        report_refusal(commands, reasons, caps)
        return

    try:
        response = github.receive_pack(raw)
    except (Refused, OSError, http.client.HTTPException) as e:
        log(f"{repo}: {e}")
        report_refusal(commands, [str(e)] * len(commands), caps)
        return
    while data := response.read1(CHUNK):
        send(data)
    log(f"{repo}: forwarded {names}")


try:
    main()
except (Refused, EOFError, OSError, http.client.HTTPException) as e:
    log(str(e))
    sys.exit(1)
