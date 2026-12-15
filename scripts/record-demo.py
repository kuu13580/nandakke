#!/usr/bin/env python3
"""README 用のデモを場面ごとに録画する。本物の zsh と claude を疑似端末で動かし、asciicast v2 で書き出す。
claude を待つ間だけ早送りする (スピナーの秒数は実際の値のまま)。agg があれば GIF まで作る。

    python3 scripts/record-demo.py [explain|rewrite|man ...]
    → docs/<場面>.gif (agg が無ければ docs/<場面>.cast だけ)
"""
import fcntl
import json
import os
import pty
import random
import select
import shutil
import struct
import subprocess
import sys
import tempfile
import termios
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DOCS = os.path.join(ROOT, "docs")
COLS = 90
FAST = 4.0
AGG = os.environ.get("AGG") or shutil.which("agg")


class Rec:
    def __init__(self, rows):
        self.rows = rows
        self.events = []
        self.waits = []
        zdotdir = tempfile.mkdtemp(prefix="nandakke-demo.")
        with open(os.path.join(zdotdir, ".zshrc"), "w") as f:
            f.write("PS1='%F{blue}~/work%f %# '\n")
            f.write("setopt interactivecomments\n")
            f.write("unset HISTFILE\n")
            f.write(f"source {ROOT}/nandakke.zsh\n")
        env = {
            "HOME": os.environ["HOME"],
            "PATH": os.environ["PATH"],
            "TERM": "xterm-256color",
            "LANG": "C.UTF-8",
            "ZDOTDIR": zdotdir,
            "MANPAGER": "less",
            "PAGER": "less",
        }
        self.pid, self.fd = pty.fork()
        if self.pid == 0:
            os.execvpe("zsh", ["zsh", "-i"], env)
        fcntl.ioctl(self.fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, COLS, 0, 0))
        self.start = time.monotonic()
        self.pump(1.5)
        self.events.clear()
        self.start = time.monotonic()
        self.send("\x0c")
        self.pump(0.3)

    def now(self):
        return time.monotonic() - self.start

    def pump(self, seconds):
        end = time.monotonic() + seconds
        while (left := end - time.monotonic()) > 0:
            r, _, _ = select.select([self.fd], [], [], left)
            if not r:
                return
            try:
                data = os.read(self.fd, 65536)
            except OSError:
                return
            if not data:
                return
            self.events.append([self.now(), "o", data.decode("utf-8", "replace")])

    def settle(self, quiet=1.0, limit=120):
        # スピナーは 0.1 秒ごとに描き直すので、出力が止まったら結果まで出たとみなす
        t0 = self.now()
        end = time.monotonic() + limit
        while time.monotonic() < end:
            n = len(self.events)
            self.pump(quiet)
            if len(self.events) == n:
                break
        self.waits.append((t0, self.now() - quiet))

    def send(self, keys):
        os.write(self.fd, keys.encode())

    def type(self, text):
        for ch in text:
            self.send(ch)
            self.pump(random.uniform(0.02, 0.05))

    def save(self, name):
        os.kill(self.pid, 9)
        for e in self.events:
            t = e[0]
            cut = sum((min(t, b) - a) * (1 - 1 / FAST) for a, b in self.waits if t > a)
            e[0] = round(t - cut, 4)
        os.makedirs(DOCS, exist_ok=True)
        cast = os.path.join(DOCS, f"{name}.cast")
        with open(cast, "w") as f:
            f.write(json.dumps({"version": 2, "width": COLS, "height": self.rows}) + "\n")
            for e in self.events:
                f.write(json.dumps(e, ensure_ascii=False) + "\n")
        print(f"{name}: {self.events[-1][0]:.1f}s")
        if AGG:
            gif = os.path.join(DOCS, f"{name}.gif")
            subprocess.run([AGG, "--font-family", "DejaVu Sans Mono,Noto Sans Mono CJK JP", "--font-size", "16",
                            "--theme", "github-dark", "--last-frame-duration", "4", cast, gif],
                           check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            os.remove(cast)


def explain():
    r = Rec(22)
    r.type("tar -xzf backup.tgz -C /tmp")
    r.pump(0.4)
    r.send("\x1be")
    r.settle()
    r.save("explain")


def rewrite():
    r = Rec(12)
    r.type("grep -rn TODO . # .ts だけ")
    r.pump(0.4)
    r.send("\r")
    r.settle()
    r.save("rewrite")


def man():
    r = Rec(12)
    r.type("tar -xzf backup.tgz")
    r.send("\x01")
    for _ in range(5):
        r.send("\x1bOC")
        r.pump(0.08)
    r.pump(0.3)
    r.send("\x1bh")
    r.pump(2.5)
    r.send("q")
    r.pump(0.8)
    r.save("man")


SCENES = {"explain": explain, "rewrite": rewrite, "man": man}

if __name__ == "__main__":
    for name in sys.argv[1:] or SCENES:
        SCENES[name]()
