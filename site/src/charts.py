# SPDX-License-Identifier: GPL-3.0-or-later
"""The charts of the site, as HTML made by build.py: no library and nothing to load. The lines are an SVG stretched over the plot, the
words and the dots are HTML placed on it by percent, so that the text keeps its size on a phone. Under every chart is a table with its
numbers; static/charts.js reads that table for the hairline and the box of numbers under the pointer.

One colour for one thing on the whole site: "real" (amber) is the real film or paper, by its maker or by scans; "app" (blue) is
Enlarger; "calm" (grey) is what they are held against. Both pass the check for colour blindness on the site's dark panels.
"""
import html

esc = html.escape
NAMES = {"real", "app", "calm"}


def num(v):
    return "–" if v is None else str(v).replace("-", "−")


def at(pts, x):
    """the value of a line [(x, y)] at x"""
    pts = [q for q in pts if q[1] is not None]
    for (a, b), (c, d) in zip(pts, pts[1:]):
        if x <= c:
            return b + (d - b) * max(x - a, 0) / (c - a)
    return pts[-1][1]


class Plot:
    def __init__(self, x, y, small=False):
        self.x, self.y, self.small, self.svg, self.over, self.keys = x, y, small, [], [], []

    def px(self, v):
        return 100 * (v - self.x[0]) / (self.x[1] - self.x[0])

    def py(self, v):
        return 100 - 100 * (v - self.y[0]) / (self.y[1] - self.y[0])

    def inside(self, pts):
        """the points of a line within the plot, cut exactly at its edges"""
        out = []
        for (a, b), (c, d) in zip(pts, pts[1:]):
            if c < self.x[0] or a > self.x[1]:
                continue
            at = lambda v: b + (d - b) * (v - a) / (c - a)
            p, q = (max(a, self.x[0]), min(c, self.x[1]))
            out += [(p, at(p))] * (not out) + [(q, at(q))]
        return out

    def key(self, kind, mark, name):
        assert kind in NAMES
        if name:
            self.keys.append((kind, mark, name))

    def line(self, kind, pts, name=None, dashed=False):
        d = " ".join(f"{self.px(a):.2f},{min(max(self.py(b), 0), 100):.2f}" for a, b in self.inside(pts))
        self.svg.append(f'<polyline class="l {kind}{" dash" if dashed else ""}" points="{d}"/>')
        self.key(kind, "dash" if dashed else "line", name)

    def band(self, kind, pts, name=None):
        """[(x, low, high)]"""
        d = " ".join(f"{self.px(a):.2f},{self.py(h):.2f}" for a, _, h in pts) + " " + " ".join(f"{self.px(a):.2f},{self.py(l):.2f}" for a, l, _ in reversed(pts))
        self.svg.append(f'<polygon class="b {kind}" points="{d}"/>')
        self.key(kind, "band", name)

    def dots(self, kind, pts, name=None):
        self.over += [f'<i class="dot {kind}" style="left:{self.px(a):.2f}%;top:{self.py(b):.2f}%"></i>' for a, b in pts]
        self.key(kind, "dot", name)

    def mark(self, v, text, side="right"):
        """a dashed line at one place of the x axis, with its name; side: "left" or "right" of it, and "low" where the top is taken"""
        self.svg.append(f'<line class="ref" x1="{self.px(v):.2f}" x2="{self.px(v):.2f}" y1="0" y2="100"/>')
        self.over.append(f'<span class="reft {side}" style="left:{self.px(v):.2f}%">{text}</span>')

    def html(self, xt, yt, xname="", yname="", label=""):
        grid = "".join(f'<line class="g" x1="0" x2="100" y1="{self.py(v):.2f}" y2="{self.py(v):.2f}"/>' for v, _ in yt)
        ys = "".join(f'<span style="top:{self.py(v):.2f}%">{t}</span>' for v, t in yt)
        xs = "".join(f'<span{" class=alt" if i % 2 else ""} style="left:{self.px(v):.2f}%">{t}</span>' for i, (v, t) in enumerate(xt))
        return (f'<div class="plot{" small-plot" if self.small else ""}">' + (f'<p class="yname">{yname}</p>' if yname else "") +
                f'<div class="ys" aria-hidden="true">{ys}</div><div class="area" role="img" aria-label="{esc(label)}"><svg viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true">{grid}{"".join(self.svg)}</svg>{"".join(self.over)}</div>'
                f'<div class="xs" aria-hidden="true">{xs}</div>' + (f'<p class="xname">{xname}</p>' if xname else "") + "</div>")

    def legend(self):
        return '<ul class="keys">' + "".join(f'<li><i class="{m} {k}"></i>{n}</li>' for k, m, n in self.keys) + "</ul>" if len(self.keys) > 1 else ""


def table(plot, heads, rows, first):
    """rows: [(place on the x axis, its name, value, value, ...)]; heads: [(kind or "", name)] of the values"""
    h = "".join(f'<th{f" data-k={k}" if k else ""}>{n}</th>' for k, n in heads)
    b = "".join(f'<tr data-x="{plot.px(r[0]):.2f}"><th scope="row">{r[1]}</th>' + "".join(f"<td>{num(v)}</td>" for v in r[2:]) + "</tr>" for r in rows)
    return f'<details class="nums"><summary>The numbers</summary><div class="tblw"><table class="num"><thead><tr><th>{first}</th>{h}</tr></thead><tbody>{b}</tbody></table></div></details>'


def figure(title, text, plot_html, legend="", numbers="", source=""):
    return (f'<figure class="chart panel"><figcaption><h3>{title}</h3><p>{text}</p></figcaption>{legend}{plot_html}{numbers}'
            + (f'<p class="src">{source}</p>' if source else "") + "</figure>")


def bars(rows, top):
    """[(kind, name, words, value, text)]"""
    return '<div class="bars">' + "".join(
        f'<div class="bar-row"><span><b>{n}</b><small>{w}</small></span><span class="bar"><i class="{k}" style="width:{100 * v / top:.1f}%"></i><b>{t}</b></span></div>' for k, n, w, v, t in rows) + "</div>"
