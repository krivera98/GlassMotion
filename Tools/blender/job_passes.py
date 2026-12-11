import sys, math, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from paper import render_sheet
from shapes import *
W, H, PAD = 364, 170, 12
which = sys.argv[1:] or ['movie', 'library', 'flight']

def smooth(t): t = max(0.0, min(1.0, t)); return t * t * (3 - 2 * t)

def curl_movie(x, y):
    # Lifted at the bottom-right corner and along the stub, a soft bow across.
    u = (x + W / 2) / W; v = (y + H / 2) / H  # v=0 bottom
    z = 0.3 + 7 * smooth((u - 0.5) / 0.5) ** 2 * smooth((0.7 - v) / 0.7)
    z += 1.5 * math.sin(math.pi * v)
    return z

def curl_library(x, y):
    u = (x + W / 2) / W; v = (y + H / 2) / H
    z = 0.4 + 1.6 * smooth((0.25 - u) / 0.25) * smooth((v - 0.6) / 0.4)  # top-left corner up
    z += 0.6 * math.sin(math.pi * v)
    return z

def fold_flight(x, y):
    # Folded once, near the stub, then flattened: a raised ridge with a sharp crest.
    u = (x + W / 2) / W; v = (y + H / 2) / H
    line_u = 0.58 + 0.05 * v
    d = abs(u - line_u) * W
    z = 0.4 + 2.8 * math.exp(-d / 26)
    z += 1.2 * smooth((u - 0.8) / 0.2) * smooth((0.4 - v) / 0.4)
    return z

if 'movie' in which:
    render_sheet('pass-movie', W, H, PAD, ticket(W, H, 278), curl_movie, nx=360)
if 'library' in which:
    render_sheet('pass-library', W, H, PAD, ticket(W, H, None, corner=5), curl_library, nx=360, bump=0.35)
if 'flight' in which:
    render_sheet('pass-flight', W, H, PAD, ticket(W, H, 268), fold_flight, nx=480)
