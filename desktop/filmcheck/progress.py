# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""A small local page that follows a filmcheck run: what is done, how long it has taken, how long is left.

    .venv/bin/python filmcheck/progress.py [--log LOG] [--port 8777] [--proc 'tools/filmcheck.py ']

then open http://127.0.0.1:8777. It only reads the run's log (and the process list, for when it started)."""
import argparse
import json
import re
import subprocess
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

LOG = Path("/tmp/filmcheck-work/work/variants.log")   # the work folder of README "A new analysis"; --log for another
# the variants run, in the order it develops: (name, batches of jobs). A batch is 13 films x 5 frames;
# the class-multiplier sets are 45 films x 3 frames, four of them when the winner was re-fitted
PLAN = [("No grain: the sensor noise", [65]),
        ("No grain, with stronger colour noise suppression", [65]),
        ("V0: now", [65]),
        ("V1: the proposed values", [65]),
        ("V2: + almost only luma grain (2 passes)", [65, 65]),
        ("V3: + finer grain (3 passes)", [65, 65, 65]),
        ("V4: + weaker colour noise (3 passes)", [65, 65, 65]),
        ("Group multipliers for all 45 films (4 sets)", [135, 135, 135, 135])]
BATCH = re.compile(r"^\s*(\d+)/(\d+) developed, (\d+) s")


PROC = "tools/filmcheck.py "     # the run's command line, for pgrep (--proc for another script)


def run_info():
    """When the run's process started (seconds ago), or None if it is not running."""
    try:
        out = subprocess.run(["pgrep", "-f", PROC], capture_output=True, text=True).stdout.split()
        for pid in out:
            et = subprocess.run(["ps", "-o", "etimes=", "-p", pid], capture_output=True, text=True).stdout.strip()
            if et:
                return int(et)
    except OSError:
        pass
    return None


def plan_for(log):
    """plan.json beside the log, if the run wrote one: [{"name", "batches"}], and maybe "started"."""
    p = log.parent / "plan.json"
    try:
        d = json.loads(p.read_text())
        if isinstance(d, dict):
            return [(x["name"], x["batches"]) for x in d["stages"]], d.get("started")
        return [(x["name"], x["batches"]) for x in d], None
    except (OSError, ValueError, KeyError, TypeError):
        return PLAN, None


def status(log):
    plan, started = plan_for(log)
    lines = log.read_text(errors="replace").splitlines() if log.exists() else []
    # only the latest run: from the last "== <run>" header on ("== <run> done in N s" closes a run, it doesn't start one)
    heads = [i for i, ln in enumerate(lines) if ln.startswith("== ") and " done in " not in ln]
    if heads:
        lines = lines[heads[-1]:]
    plan = [(n, [b for b in bs if b]) for n, bs in plan]
    plan = [(n, bs) for n, bs in plan if bs]
    done_batches, cur, results, notes = [], None, [], []
    for ln in lines:
        m = BATCH.match(ln)
        if m:
            i, n = int(m[1]), int(m[2])
            if i == n:
                done_batches.append(n)
                cur = None
            else:
                cur = (i, n)
            continue
        m = re.match(r"^(V\d) (\{.*\})$", ln)
        if m:
            results.append({"v": m[1], **json.loads(m[2])})
        elif ln.startswith(("winner:", "class ", "written")):
            notes.append(ln.strip())
    # place the batches on the plan
    stages, k = [], 0
    total = sum(sum(b) for _, b in plan)
    done_jobs = sum(done_batches) + (cur[0] if cur else 0)
    for name, batches in plan:
        st_total = sum(batches)
        st_done = 0
        for b in batches:
            if k < len(done_batches):
                st_done += b
                k += 1
            elif k == len(done_batches) and cur:
                st_done += cur[0]
                k += 1
                break
            else:
                break
        stages.append({"name": name, "done": min(st_done, st_total), "total": st_total})
    running = run_info()
    elapsed = running if running is not None else (time.time() - started if started else None)
    finished = bool(notes and notes[-1].startswith("written")) or any(" done in " in ln for ln in lines if ln.startswith("== "))
    left = None
    if elapsed and done_jobs:
        left = elapsed / done_jobs * (total - done_jobs)
    return {"stages": stages, "done": done_jobs, "total": total, "elapsed": elapsed, "left": left,
            "running": running is not None, "finished": finished, "results": results, "notes": notes,
            "log_age": time.time() - log.stat().st_mtime if log.exists() else None,
            "tail": lines[-6:]}


PAGE = """<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>Film comparison: progress</title>
<style>
body { background:#181614; color:#e9e2d6; font:15px/1.5 "Fira Sans",system-ui,sans-serif; margin:0; padding:32px 40px; }
h1 { font-size:22px; font-weight:600; margin:0 0 4px; } .sub { color:#9a9086; margin-bottom:24px; }
.big { display:flex; gap:40px; margin:0 0 28px; } .big div b { display:block; font-size:30px; font-weight:600; }
.big div span { color:#9a9086; font-size:13px; letter-spacing:.08em; text-transform:uppercase; }
.bar { height:8px; background:#2a2622; border-radius:4px; overflow:hidden; } .bar i { display:block; height:100%; background:#e5483a; }
.all .bar { height:12px; margin-bottom:28px; }
.st { display:grid; grid-template-columns: 22px 1fr 160px 70px; gap:12px; align-items:center; padding:7px 0; border-bottom:1px solid #2a2622; }
.st .n { color:#9a9086; font-variant-numeric:tabular-nums; text-align:right; } .st.done { color:#8fd99a; } .st.todo { color:#7d746b; }
table { border-collapse:collapse; margin-top:12px; } td,th { padding:4px 14px 4px 0; text-align:left; font-variant-numeric:tabular-nums; }
th { color:#9a9086; font-weight:500; font-size:13px; }
h2 { font-size:16px; font-weight:600; margin:32px 0 6px; } pre { color:#9a9086; font-size:12.5px; white-space:pre-wrap; }
.dot { display:inline-block; width:9px; height:9px; border-radius:50%; margin-right:8px; background:#5cc46a; }
.dot.off { background:#7d746b; }
</style></head><body>
<h1>Comparing the films with real scans</h1>
<div class="sub" id="sub"></div>
<div class="big"><div><span>Elapsed</span><b id="el">–</b></div><div><span>Left (about)</span><b id="left">–</b></div>
<div><span>Done</span><b id="pct">–</b></div><div><span>End (about)</span><b id="eta">–</b></div></div>
<div class="all"><div class="bar"><i id="allbar" style="width:0"></i></div></div>
<div id="stages"></div>
<h2>Results so far</h2>
<div class="sub" style="margin:0">Mean error against the real scans (less is better) and how many films are within their spread (more is better).</div>
<div id="res">none yet</div>
<h2>Last lines of the log</h2><pre id="tail"></pre>
<script>
const dur = (s) => { if (s == null) return '–'; s = Math.round(s); const h = Math.floor(s/3600), m = Math.floor(s%3600/60);
  return h ? `${h} h ${m} min` : `${m} min`; };
async function tick() {
  let d; try { d = await (await fetch('/status')).json(); } catch (e) { document.getElementById('sub').textContent = 'the page cannot connect'; return; }
  document.getElementById('sub').innerHTML = `<span class="dot ${d.running ? '' : 'off'}"></span>` +
    (d.finished ? 'Done.' : d.running ? 'Running.' : 'Not running at the moment (the agent is measuring or waiting between steps).') +
    (d.log_age != null ? ` Last line in the log ${dur(d.log_age)} ago.` : '');
  document.getElementById('el').textContent = dur(d.elapsed);
  document.getElementById('left').textContent = d.finished ? '0' : dur(d.left);
  const pct = d.total ? Math.round(100 * d.done / d.total) : 0;
  document.getElementById('pct').textContent = pct + '%';
  document.getElementById('allbar').style.width = pct + '%';
  document.getElementById('eta').textContent = d.left != null && !d.finished
    ? new Date(Date.now() + d.left * 1000).toLocaleTimeString('en-GB', {hour:'2-digit', minute:'2-digit'}) : '–';
  document.getElementById('stages').innerHTML = d.stages.map((s) => {
    const cls = s.done >= s.total ? 'done' : s.done ? '' : 'todo';
    const ico = s.done >= s.total ? '✓' : s.done ? '▸' : '';
    return `<div class="st ${cls}"><span>${ico}</span><span>${s.name}</span>
      <div class="bar"><i style="width:${100*s.done/s.total}%"></i></div><span class="n">${s.done}/${s.total}</span></div>`; }).join('');
  if (d.results.length) {
    const f = (x, k) => x[k] ? `${x[k].mae.toFixed(2)} · ${x[k].inside}/${x[k].of}` : '–';
    document.getElementById('res').innerHTML = '<table><tr><th></th><th>Grain strength</th><th>Coarseness (rho1)</th><th>Colour noise</th><th>By tone</th></tr>' +
      d.results.map((x) => `<tr><td><b>${x.v}</b></td><td>${f(x,'grain')}</td><td>${f(x,'rho1')}</td><td>${f(x,'chroma')}</td><td>${f(x,'bins')}</td></tr>`).join('') +
      '</table>' + (d.notes.length ? `<pre>${d.notes.join('\\n')}</pre>` : '');
  }
  document.getElementById('tail').textContent = d.tail.join('\\n');
}
tick(); setInterval(tick, 3000);
</script></body></html>"""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--log", type=Path, default=LOG)
    ap.add_argument("--port", type=int, default=8777)
    ap.add_argument("--proc", default=PROC, help="the run's command line, as pgrep -f matches it")
    a = ap.parse_args()
    globals()["PROC"] = a.proc

    class H(BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path.startswith("/status"):
                body, ctype = json.dumps(status(a.log)).encode(), "application/json"
            else:
                body, ctype = PAGE.encode(), "text/html; charset=utf-8"
            self.send_response(200)
            self.send_header("Content-Type", ctype)
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *_):
            pass

    print(f"http://127.0.0.1:{a.port}", flush=True)
    ThreadingHTTPServer(("127.0.0.1", a.port), H).serve_forever()


if __name__ == "__main__":
    main()
