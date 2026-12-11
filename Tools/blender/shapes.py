from PIL import Image, ImageDraw
import math, random
Q = 6  # mask pixels per point

def tear(i):
    return 1.6 + 1.1 * math.sin(i * 2.7) + 0.7 * math.sin(i * 5.3 + 1) + 0.4 * math.sin(i * 11.1)

def ticket(w, h, notch_x=None, r=9, corner=12, perf=True, notch_y=None, torn_left=False):
    """As TicketShape in PassCards.swift."""
    m = Image.new('L', (int(w * Q), int(h * Q)), 0); d = ImageDraw.Draw(m)
    if torn_left:
        d.rounded_rectangle((0, 0, w * Q - 1, h * Q - 1), radius=corner * Q, fill=255)
        d.rectangle((0, 0, corner * Q, h * Q), fill=255)
        steps = int(h / 2.5)
        pts = [(0, 0)] + [(tear(i) * Q, i * h / steps * Q) for i in range(steps + 1)] + [(0, h * Q)]
        d.polygon(pts, fill=0)
    else:
        d.rounded_rectangle((0, 0, w * Q - 1, h * Q - 1), radius=corner * Q, fill=255)
    if notch_x is not None:
        for y in (0, h):
            d.ellipse(((notch_x - r) * Q, (y - r) * Q, (notch_x + r) * Q, (y + r) * Q), fill=0)
        if perf:
            y = r + 5
            while y < h - r - 4:
                d.ellipse(((notch_x - 1.1) * Q, (y - 1.1) * Q, (notch_x + 1.1) * Q, (y + 1.1) * Q), fill=0)
                y += 5
    if notch_y is not None:
        for x in (0, w):
            d.ellipse(((x - r) * Q, (notch_y - r) * Q, (x + r) * Q, (notch_y + r) * Q), fill=0)
        if perf:
            x = r + 5
            while x < w - r - 4:
                d.ellipse(((x - 1.1) * Q, (notch_y - 1.1) * Q, (x + 1.1) * Q, (notch_y + 1.1) * Q), fill=0)
                x += 5
    return m

def rect(w, h, box, corner=0):
    """box in points (x0, y0, x1, y1), top-left origin."""
    m = Image.new('L', (int(w * Q), int(h * Q)), 0)
    ImageDraw.Draw(m).rounded_rectangle([v * Q for v in box], radius=corner * Q, fill=255)
    return m

def deckle(w, h, step):
    """Wavy cut edge, the same as FramePainter.deckleEdge: scallops cut into the rect."""
    pts = []
    depth = step * 0.3
    def edge(a, b, inward):
        L = math.hypot(b[0] - a[0], b[1] - a[1]); n = max(2, int(L / step))
        for i in range(n):
            p0 = (a[0] + (b[0] - a[0]) * i / n, a[1] + (b[1] - a[1]) * i / n)
            p1 = (a[0] + (b[0] - a[0]) * (i + 1) / n, a[1] + (b[1] - a[1]) * (i + 1) / n)
            c = ((p0[0] + p1[0]) / 2 + inward[0] * depth, (p0[1] + p1[1]) / 2 + inward[1] * depth)
            for k in range(8):
                t = k / 8
                pts.append(((1-t)**2*p0[0] + 2*(1-t)*t*c[0] + t*t*p1[0], (1-t)**2*p0[1] + 2*(1-t)*t*c[1] + t*t*p1[1]))
    edge((0, 0), (w, 0), (0, 1)); edge((w, 0), (w, h), (-1, 0))
    edge((w, h), (0, h), (0, -1)); edge((0, h), (0, 0), (1, 0))
    m = Image.new('L', (int(w * Q), int(h * Q)), 0)
    ImageDraw.Draw(m).polygon([(x * Q, y * Q) for x, y in pts], fill=255)
    return m
