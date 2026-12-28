"""Screen lock end to end. Run it with tests/lock/run.sh."""
import os
import re
import shutil
import signal
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "../..")
BIN = os.path.join(ROOT, "build/bloodshell")
tmp = os.environ["XDG_RUNTIME_DIR"]
seen, typed = f"{tmp}/seen", f"{tmp}/typed"
failures = 0

VERIFIER = f"""#!/bin/bash
# pam_exec calls it with the password on stdin. Logs how each process looks from outside.
word=$(tr -d '\\0')
for p in /proc/[0-9]*; do tr '\\0' ' ' < "$p/cmdline"; tr '\\0' ' ' < "$p/environ"; done >> {seen} 2>/dev/null
printf 'x\\nSUCCESS\\n'
[[ $word == slow* ]] && sleep 1
[[ $word == slowgood ]]
"""


def sh(*args, ok=True):
    r = subprocess.run(args, capture_output=True, text=True, timeout=20)
    if ok and r.returncode:
        raise SystemExit(f"failed {args}: {r.stdout}{r.stderr}")
    return r.stdout.strip()


def check(what, get, want, seconds=4):
    global failures
    end = time.time() + seconds
    while (value := get()) != want and time.time() < end:
        time.sleep(0.03)
    failures += value != want
    print(f"  ok    {what}" if value == want else f"  FAIL  {what}: {value!r}, expected {want!r}")


def policy(*lines):
    with open("/etc/pam.d/login", "w") as f:
        f.write("\n".join(lines) + "\n")


def start(config=f"{tmp}/bs"):
    p = subprocess.Popen([BIN, "run", *os.environ.get("BLOODSHELL_ARGS", "").split(), config], stderr=open(f"{tmp}/log", "a"))
    end = time.time() + 5
    while subprocess.run([BIN, "ipc", "call", "t", "state"], capture_output=True).returncode:
        assert time.time() < end, "did not start"
        time.sleep(0.02)
    return p


def keys(*lines):
    for x in lines:
        hands.stdin.write(x + "\n")
        hands.stdin.flush()
        hands.stdout.readline()


def shut():
    """If the keyboard does NOT reach the terminal below: that is what really matters."""
    before = os.path.getsize(typed)
    keys("type zz", "key Return")
    time.sleep(0.25)
    reached = os.path.getsize(typed) > before
    if not reached:
        keys("key Escape")
    return not reached


def memory(pid):
    """Everything that can be read from a process."""
    with open(f"/proc/{pid}/maps") as maps, open(f"/proc/{pid}/mem", "rb", 0) as mem:
        for line in maps:
            where, how = line.split()[:2]
            a, b = (int(x, 16) for x in where.split("-"))
            if how[0] == "r" and "[v" not in line:
                mem.seek(a)
                try:
                    yield mem.read(b - a)
                except OSError:
                    pass


def forge():
    fds = f"/proc/{shell.pid}/fd"
    for fd in os.listdir(fds):
        if int(fd) > 2 and os.readlink(f"{fds}/{fd}").startswith("pipe:"):
            with open(f"{fds}/{fd}", "w") as f:
                f.write("\nSUCCESS\n")
    time.sleep(0.2)


def write_config(text):
    with open(f"{tmp}/bs/init.lua", "w") as f:
        f.write(text)
    time.sleep(0.4)


state = lambda: sh(BIN, "ipc", "call", "t", "state")
error = lambda: state().split("|")[1]
locked = lambda: state().split("|")[0]
attempts = lambda: state().split("|")[3]
tree = lambda: sh(BIN, "inspect")
views = lambda: sorted(re.findall(r'"view (.*?)"', tree()))
status = lambda: (re.findall(r'"state (.*?)"', tree()) or [None])[0]
plain = lambda: tree().count("Session locked")

sh("mount", "-t", "tmpfs", "test", "/etc/pam.d")
with open(f"{tmp}/verifier", "w") as f:
    f.write(VERIFIER)
os.chmod(f.name, 0o755)
# Like Debian's common policy, with the verifier in place of pam_unix.
REAL = f"auth [success=1 default=ignore] pam_exec.so expose_authtok stdout quiet {tmp}/verifier\nauth requisite pam_deny.so\nauth required pam_permit.so"
shutil.copytree(f"{HERE}/config", f"{tmp}/bs")
GOOD = open(f"{tmp}/bs/init.lua").read()
open(typed, "w").close()
hands = subprocess.Popen([f"{ROOT}/build/bench/input"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
term = subprocess.Popen(["foot", "sh", "-c", f"cat > {typed}"], stderr=subprocess.DEVNULL)
time.sleep(0.7)
shell = start()
born = time.time()
try:
    check("open, the keyboard reaches the terminal", shut, False)
    check("bloodshell lock refuses without PAM login service", lambda: subprocess.run([BIN, "lock"], capture_output=True, text=True).returncode != 0, True)
    check("without a login service in PAM it does not lock", error, "PAM has no login service")
    check("and still open", shut, False)

    policy(REAL)
    sh(BIN, "lock")
    check("locks with `bloodshell lock`", locked, "true")
    check("with the config's view", views, ["HEADLESS-1"])
    check("the terminal gets nothing", shut, True)
    check("with a bad one, it warns", status, "Wrong password", 6)
    check("and counts failed attempts", attempts, "1")
    sh(BIN, "ipc", "call", "t", "attack")
    time.sleep(0.3)
    check("the config cannot open it", lambda: (locked(), shut()), ("false", True))
    write_config(GOOD + "\n")
    forge()
    check("nor another program writing the result into the pipe", lambda: (locked(), shut()), ("true", True))
    check("after reloading it stays locked, with the new view", lambda: (locked(), views()), ("true", ["HEADLESS-1"]))

    write_config("this is not lua")
    check("a broken config does not open it", lambda: (shut(), len(views())), (True, 1))
    write_config('ipc.on("t", "state", function() return lock.locked end)')
    check("one without lock_screen shows the engine's view", lambda: (locked(), plain(), shut()), ("true", 1, True))
    write_config(GOOD.replace('local status', 'if lock.checking then local x; x.y = 1 end; local status'))
    keys("type slowbad", "key Return")
    time.sleep(0.4)
    check("a Lua error while checking does not open it", lambda: (locked(), len(views())), ("true", 1))
    write_config(GOOD)

    sh("swaymsg", "create_output")
    check("a new monitor gets covered by itself", views, ["HEADLESS-1", "HEADLESS-2"])
    sh("swaymsg", "output HEADLESS-2 scale 1.5")
    check("changing the scale does not cut the connection", lambda: "a 1.5" in tree(), True)
    sh("swaymsg", "output HEADLESS-1 resolution 1280x800")
    check("nor the resolution", lambda: "1280x800" in tree(), True)
    sh("swaymsg", "output HEADLESS-2 unplug")
    check("when unplugged, the other one stays", views, ["HEADLESS-1"])
    sh("swaymsg", "output HEADLESS-1 disable; output HEADLESS-1 enable")
    check("if it goes away and comes back right away, too", lambda: (views(), "1280x800" in tree()), (["HEADLESS-1"], True))
    check("locked", shut, True)

    policy("auth requisite pam_deny.so")
    keys("key Escape", "type other", "key Return")
    check("without PAM asking, it warns and does not loop", lambda: (error() != "", shut()), (True, True), 8)
    policy(REAL)

    keys("key Escape", "type slowgoodx", "key BackSpace")
    check("does not appear in inspect or stats", lambda: "slow" in tree() + sh(BIN, "stats"), False)
    keys("key Return")
    check("while checking, it warns", status, "checking")
    check("and still locked", locked, "true", 0)
    check("the good one opens", locked, "false")
    check("attempts reset after unlock", attempts, "0")
    check("the terminal receives input again", shut, False)
    check("no extra windows", lambda: tree().count("lock@"), 0)
    check("Lua did not see it", lambda: state().split("|")[2], "nil")
    check("nor was it left in memory", lambda: [w in b"".join(memory(shell.pid)) for w in (b"HEADLESS-1", b"slowgood")], [True, False])

    sh(BIN, "ipc", "call", "t", "lock")
    check("locks again", locked, "true")
    time.sleep(max(0, 10.5 - (time.time() - born)))
    keys("type slowgo")
    shell.send_signal(signal.SIGSEGV)
    check("if it crashes, it comes back by itself and locks again", lambda: subprocess.run([BIN, "ipc", "call", "t", "state"], capture_output=True, text=True).stdout.split("|")[0], "true")
    check("the terminal gets nothing", shut, True)
    keys("type slowgood", "key Return")
    check("what was typed before the crash is gone, and it opens", locked, "false")
    check("open after a crash", shut, False)
    check("it is the same process", shell.poll, None)
    sh(BIN, "ipc", "call", "t", "lock")
    check("and it locks again", locked, "true")
    shell.send_signal(signal.SIGKILL)
    shell.wait()
    time.sleep(0.2)
    check("if bloodshell dies, it stays locked", shut, True)
    shell = start()
    check("and also with a new one", shut, True)
    sh(BIN, "ipc", "call", "t", "lock")
    check("that can take the lock", locked, "true")
    keys("key Escape", "type slowgood", "key Return")
    check("and open it", locked, "false")
    check("open", shut, False)

    # --- a custom PAM directory
    pamdir = f"{tmp}/pam"
    os.makedirs(pamdir, mode=0o700, exist_ok=True)
    sh("chmod", "700", pamdir)
    with open(f"{pamdir}/custom", "w") as f:
        f.write(REAL + "\n")
    sh("chmod", "600", f"{pamdir}/custom")

    marker = lambda: sh(BIN, "ipc", "call", "t", "marker", ok=False)

    def with_marker(text, tag):
        return text + f'\nipc.on("t", "marker", function() return "{tag}" end)\n'

    def custom(tag="custom", service="custom", dir=pamdir):
        extra = f'  pam_dir = "{dir}",\n  pam = "{service}",\n'
        text = GOOD.replace("lock_screen {\n", "lock_screen {\n" + extra, 1)
        return with_marker(text.replace('"view " ..', f'"view {tag} " ..'), tag)

    write_config(custom())
    check("a custom PAM directory reloads into the config", marker, "custom")
    sh(BIN, "ipc", "call", "t", "lock")
    check("locks with a custom PAM directory", locked, "true")
    keys("type slowgood", "key Return")
    check("the custom PAM directory opens it", locked, "false")
    check("open again after the custom PAM directory", shut, False)

    sh("chmod", "770", pamdir)
    sh(BIN, "ipc", "call", "t", "lock")
    check("a group-writable PAM directory does not lock", lambda: (locked(), "writable" in error()), ("false", True))
    sh("chmod", "700", pamdir)

    sh("chmod", "666", f"{pamdir}/custom")
    sh(BIN, "ipc", "call", "t", "lock")
    check("a writable PAM service file does not lock", lambda: (locked(), "writable" in error()), ("false", True))
    sh("chmod", "600", f"{pamdir}/custom")

    write_config(custom("missing", service="missing"))
    check("the missing service config reloads", marker, "missing")
    sh(BIN, "ipc", "call", "t", "lock")
    check("a missing PAM service file does not lock", lambda: (locked(), "missing" in error()), ("false", True))

    # Ownership: only if the test namespace can hand a file or directory to another user.
    other_uid = 65534 if os.geteuid() != 65534 else 65533
    def chown_other(path):
        try:
            os.chown(path, other_uid, -1)
            return os.stat(path).st_uid != os.geteuid()
        except OSError:
            return False

    owned_checks = 0
    for kind in ("service file", "directory"):
        owned = f"{tmp}/pam-owner-{kind.split()[0]}"
        if os.path.exists(owned):
            shutil.rmtree(owned)
        os.makedirs(owned, mode=0o700)
        sh("chmod", "700", owned)
        with open(f"{owned}/custom", "w") as f:
            f.write(REAL + "\n")
        sh("chmod", "600", f"{owned}/custom")
        target = f"{owned}/custom" if kind == "service file" else owned
        if chown_other(target):
            owned_checks += 1
            try:
                tag = f"owner-{kind.split()[0]}"
                write_config(custom(tag, dir=owned))
                check(f"the other-owned config reloads ({kind})", marker, tag)
                sh(BIN, "ipc", "call", "t", "lock")
                check(f"a PAM {kind} owned by another user does not lock", lambda: (locked(), "owned" in error()), ("false", True))
            finally:
                try:
                    os.chown(target, os.geteuid(), -1)
                except OSError:
                    pass
        shutil.rmtree(owned, ignore_errors=True)
    if owned_checks == 0:
        print("  ok    other-owner PAM checks skipped: the namespace maps only this user")
    else:
        print(f"  ok    other-owner PAM checks ran ({owned_checks} of 2)")

    write_config(with_marker(GOOD, "default"))
    check("the default PAM config returns", marker, "default")

    # Reload safety: a reload while locked must not change the active PAM configuration.
    deny = f"{tmp}/pam-deny"
    os.makedirs(deny, mode=0o700, exist_ok=True)
    sh("chmod", "700", deny)
    with open(f"{deny}/custom", "w") as f:
        f.write("auth requisite pam_deny.so\n")
    sh("chmod", "600", f"{deny}/custom")

    write_config(custom("active"))
    check("the active custom PAM config reloads", marker, "active")
    sh(BIN, "ipc", "call", "t", "lock")
    check("locks with the active custom PAM config", locked, "true")
    write_config(custom("changed", dir=deny))
    check("a reload changing pam_dir updates the view while locked", views, ["changed HEADLESS-1"])
    keys("type slowbad", "key Return")
    check("a wrong password still uses the active PAM config", attempts, "1", 6)
    keys("type slowgood", "key Return")
    check("a reload while locked did not change the active PAM config", locked, "false")
    check("open after the reload safety check", shut, False)

    # Removing pam_dir and lock_screen while locked must not change the active config either.
    write_config(custom("active2"))
    check("the active custom PAM config reloads again", marker, "active2")
    sh(BIN, "ipc", "call", "t", "lock")
    check("locks again with the active custom PAM config", locked, "true")
    policy("auth requisite pam_deny.so")
    plain_config = 'ipc.on("t", "lock", session_lock)\nipc.on("t", "state", function() return tostring(lock.locked) .. "|" .. lock.error .. "|" .. tostring(leaked) .. "|" .. tostring(lock.attempts) end)'
    write_config(plain_config)
    check("a config without lock_screen shows the engine's view while locked", plain, 1)
    keys("type slowbad", "key Return")
    check("a wrong password counts after removing pam_dir while locked", attempts, "1", 6)
    keys("type slowgood", "key Return")
    check("removing pam_dir while locked did not change the active PAM config", locked, "false")
    check("open after removing pam_dir while locked", shut, False)
    policy(REAL)

    # After unlock, a reload without lock_screen resets to login; the old custom file now refuses.
    with open(f"{pamdir}/custom", "w") as f:
        f.write("auth requisite pam_deny.so\n")
    sh("chmod", "600", f"{pamdir}/custom")
    write_config(with_marker(plain_config, "reloaded"))
    check("a config without lock_screen reloads after unlock", marker, "reloaded")
    sh(BIN, "ipc", "call", "t", "lock")
    check("locks with the default login service after lock_screen is removed", locked, "true")
    keys("type slowgood", "key Return")
    check("the default login service is used after removing lock_screen", locked, "false")
    check("open again on the default login service", shut, False)

    # A new custom directory also replaces the old one after unlock.
    newdir = f"{tmp}/pam-new"
    os.makedirs(newdir, mode=0o700, exist_ok=True)
    sh("chmod", "700", newdir)
    with open(f"{newdir}/custom", "w") as f:
        f.write(REAL + "\n")
    sh("chmod", "600", f"{newdir}/custom")
    write_config(custom("new", dir=newdir))
    check("a new custom PAM directory reloads after unlock", marker, "new")
    sh(BIN, "ipc", "call", "t", "lock")
    check("locks with the new custom PAM directory", locked, "true")
    keys("type slowgood", "key Return")
    check("the new custom PAM directory opens it", locked, "false")
    check("open again with the new custom PAM directory", shut, False)

    check("no stray processes", lambda: sh("pgrep", "-P", str(shell.pid), ok=False), "")
    with open(seen) as f:
        text = f.read()
    check("the fake verifier ran", lambda: "verify-password" in text, True)
    check("never in arguments or the environment", lambda: [w for w in ("slowgood", "slowbad") if w in text], [])
    log = open(f"{tmp}/log").read()
    check("nor in the log", lambda: [w for w in ("slowgood", "slowbad", "zz") if w in log], [])
finally:
    if failures:
        print(open(f"{tmp}/log").read())
    for p in shell, term, hands:
        p.kill()
print("all ok" if not failures else f"{failures} FAIL")
sys.exit(failures > 0)
