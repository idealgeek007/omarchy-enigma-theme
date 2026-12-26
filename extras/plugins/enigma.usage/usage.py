#!/usr/bin/env python3
"""Report what is using CPU, RAM and storage.

usage.py stream   JSON lines until stdin closes: CPU every 3 s, plus RAM and
                  storage between an "open" and a "close" line on stdin
usage.py scan     measure folder sizes with du and cache them (slow)
"""
import fcntl, json, os, re, select, subprocess, sys, time

CPU_ROWS = 12  # the widget averages these over time, so send spares
RAM_ROWS = 5
STORAGE_ROWS = 8
INTERVAL = 3.0
RAM_INTERVAL = 10.0  # reading Pss is the expensive part
MAX_AGE = 24 * 3600
HOME = os.path.expanduser("~")
CACHE_DIR = os.path.join(os.environ.get("XDG_CACHE_HOME") or HOME + "/.cache", "enigma.usage")
CACHE = CACHE_DIR + "/storage.json"
LOCK = CACHE_DIR + "/scan.lock"
SYSTEM_DIRS = ["/usr", "/opt", "/var", "/swap", "/srv"]
INTERPRETER = re.compile(r"^(node|bun|deno|python[\d.]*|MainThread|node-MainThread)$")


def read(path):
    with open(path, "rb") as f:
        return f.read().decode("utf-8", "replace")


def app_name(pid, comm):
    """A readable name that is the same for all processes of one app."""
    try:
        argv = [a for a in read(f"/proc/{pid}/cmdline").split("\0") if a]
    except OSError:
        argv = []
    if INTERPRETER.match(comm):
        base = "python" if comm.startswith("python") else "node" if "node" in comm else comm
        script = next((a for a in argv[1:] if not a.startswith("-") and "/" in a), "")
        package = re.findall(r"node_modules/((?:@[^/]+/)?[^/.][^/]*)", script)
        tool = package[-1] if package else os.path.basename(script)
        return f"{tool} ({base})"[:60] if tool else base
    # The kernel cuts names at 15 bytes; argv[0] has the rest.
    if len(comm.encode()) >= 15 and argv:
        full = os.path.basename(argv[0].split(" ")[0])
        if full.startswith(comm):
            comm = full
    return (re.sub(r"\s*\(.*$", "", comm).strip() or comm)[:60]


def memory(processes):
    """{app: bytes}. Pss splits shared pages fairly between processes. It is
    unreadable for other users' processes (containers), so for those add up
    private memory and count the app's shared memory once."""
    private, shared = {}, {}
    for pid, (_, name, _, rss, *_) in processes.items():
        if not rss:
            continue
        try:
            m = re.search(r"^Pss:\s+(\d+)", read(f"/proc/{pid}/smaps_rollup"), re.M)
            private[name] = private.get(name, 0) + (int(m[1]) * 1024 if m else 0)
            continue
        except OSError:
            pass
        try:
            kb = {k: int(v) for k, v in re.findall(r"^Rss(\w+):\s+(\d+)", read(f"/proc/{pid}/status"), re.M)}
        except OSError:
            continue  # it just exited
        private[name] = private.get(name, 0) + kb.get("Anon", 0) * 1024
        shared[name] = max(shared.get(name, 0), (kb.get("File", 0) + kb.get("Shmem", 0)) * 1024)
    return {name: size + shared.get(name, 0) for name, size in private.items()}


def sample(names):
    """{pid: (start time, name, cpu ticks, rss, parent, ticks of exited children)}
    Kernel threads count as one app."""
    page = os.sysconf("SC_PAGE_SIZE")
    out = {}
    for pid in filter(str.isdigit, os.listdir("/proc")):
        try:
            stat = read(f"/proc/{pid}/stat")
        except OSError:
            continue
        # comm may itself contain spaces and parentheses
        comm, f = stat[stat.index("(") + 1:stat.rindex(")")], stat[stat.rindex(")") + 2:].split()
        key = (pid, f[19], comm)
        if key not in names:
            names[key] = "kernel" if pid == "2" or f[1] == "2" else app_name(pid, comm)
        out[pid] = (f[19], names[key], int(f[11]) + int(f[12]), int(f[21]) * page,
                    f[1], int(f[13]) + int(f[14]))
    live = {(p, v[0]) for p, v in out.items()}
    for key in [k for k in names if (k[0], k[1]) not in live]:
        del names[key]
    return out


def cpu_by_app(before, now, elapsed):
    """{app: ticks used between two samples}. A process that came and went in
    between, such as a compiler, shows up only in its parent's exited-children
    count, so it is credited to the app that started it. Not so for systemd: it
    adopts orphans, and would be billed for their whole past."""
    alive = {pid for pid, p in now.items() if pid in before and before[pid][0] == p[0]}
    children = {}
    for pid, p in now.items():
        children[pid] = p[5] - (before[pid][5] if pid in alive else 0)
    # An exit hands the parent the child's whole lifetime; drop what was already counted.
    for pid, p in before.items():
        if pid in alive:
            continue
        parent, hops = p[4], 0
        while parent in before and parent not in alive and hops < 50:
            parent, hops = before[parent][4], hops + 1
        if parent in alive:
            children[parent] -= p[2] + p[5]
    out = {}
    for pid, p in now.items():
        own = p[2] - (before[pid][2] if pid in alive else 0)
        # More than every core could do in the time is an adopted past, too.
        exited = children[pid] if p[1] != "systemd" and 0 < children[pid] <= elapsed else 0
        out[p[1]] = out.get(p[1], 0) + max(0, own) + exited
    return out


def cpu_times():
    v = [int(x) for x in read("/proc/stat").split("\n", 1)[0].split()[1:9]]
    return sum(v), v[3]  # idle as the CPU and RAM widget counts it


def top(totals, count):
    rows = sorted(totals.items(), key=lambda kv: -kv[1])[:count]
    return [{"name": n, "value": v} for n, v in rows]


def scanning():
    try:
        with open(LOCK) as f:
            fcntl.flock(f, fcntl.LOCK_SH | fcntl.LOCK_NB)
        return False
    except BlockingIOError:
        return True
    except OSError:
        return False


def storage():
    fs = os.statvfs("/")
    total, free = fs.f_blocks * fs.f_frsize, fs.f_bfree * fs.f_frsize
    try:
        cache = json.loads(read(CACHE))
        rows, at = cache["rows"][:STORAGE_ROWS], cache["at"]
    except (OSError, ValueError, KeyError, TypeError):
        rows, at = [], 0
    return {"total": total, "used": total - free, "rows": rows,
            "age": max(0, time.time() - at) if at else -1, "scanning": scanning()}


def scan_if_old():
    s = storage()
    if not s["scanning"] and (s["age"] < 0 or s["age"] > MAX_AGE):
        subprocess.Popen([sys.executable, os.path.abspath(__file__), "scan"], start_new_session=True,
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def ram(processes):
    mem = {k: int(v) * 1024 for k, v in re.findall(r"^(\w+):\s+(\d+)", read("/proc/meminfo"), re.M)}
    return {"total": mem["MemTotal"], "used": mem["MemTotal"] - mem["MemAvailable"],
            "rows": top(memory(processes), RAM_ROWS)}


def emit(**data):
    print(json.dumps(data), flush=True)


def stream():
    names, is_open, ram_at = {}, False, 0
    before, (total0, idle0) = sample(names), cpu_times()
    due = time.monotonic() + 0.5  # first answer comes quickly
    while True:
        if select.select([0], [], [], max(0, due - time.monotonic()))[0]:
            data = os.read(0, 4096)
            if not data:
                return  # the shell is gone
            was_open, is_open = is_open, data.split()[-1:] == [b"open"]
            if is_open and not was_open:
                scan_if_old()
                emit(storage=storage())
                emit(ram=ram(sample(names)))
                ram_at = time.monotonic()
            continue
        now, (total1, idle1) = sample(names), cpu_times()
        due = time.monotonic() + INTERVAL
        elapsed = max(1, total1 - total0)
        cpu = {name: 100 * t / elapsed for name, t in cpu_by_app(before, now, elapsed).items() if t}
        emit(cpu={"percent": 100 * (1 - (idle1 - idle0) / elapsed), "rows": top(cpu, CPU_ROWS)})
        if is_open:
            emit(storage=storage())
            if time.monotonic() - ram_at >= RAM_INTERVAL:
                emit(ram=ram(now))
                ram_at = time.monotonic()
        before, total0, idle0 = now, total1, idle1


def scan():
    os.makedirs(CACHE_DIR, exist_ok=True)
    with open(LOCK, "w") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return  # the other bar's scan will do
        du = ["nice", "-n19", "ionice", "-c3", "du", "-x0B1"]
        jobs = [subprocess.Popen(du + args, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
                for args in (["-d1", "--", HOME], ["-s", "--"] + [d for d in SYSTEM_DIRS if os.path.isdir(d)])]
        rows = []
        for job in jobs:
            for line in job.communicate()[0].decode("utf-8", "replace").split("\0"):
                size, _, path = line.partition("\t")
                if path and path != HOME and int(size) > 0:
                    name = "~" + path[len(HOME):] if path.startswith(HOME + "/") else path
                    rows.append({"name": name[:200], "value": int(size)})
        rows.sort(key=lambda r: -r["value"])
        with open(CACHE + ".tmp", "w") as f:
            json.dump({"at": time.time(), "rows": rows[:20]}, f)
        os.replace(CACHE + ".tmp", CACHE)


if __name__ == "__main__":
    try:
        {"stream": stream, "scan": scan}[sys.argv[1] if len(sys.argv) > 1 else "stream"]()
    except (BrokenPipeError, KeyboardInterrupt):
        os._exit(0)
