"""Иконка: две карточки-фото веером на зелёном. Чистый Python, без библиотек."""
import math, struct, sys, zlib
N = 1024
def card(x, y, cx, cy, w, h, r, a):
    dx, dy = x - cx, y - cy
    u, v = dx*math.cos(a) + dy*math.sin(a), -dx*math.sin(a) + dy*math.cos(a)
    qx, qy = abs(u) - w/2 + r, abs(v) - h/2 + r
    d = math.hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - r
    return min(max(.5 - d, 0), 1), u, v
def mix(a, b, t): return tuple(p + (q - p)*t for p, q in zip(a, b))
rows = bytearray()
for y in range(N):
    rows.append(0)
    for x in range(N):
        c = (31, 122, 92)
        t, _, _ = card(x, y, 440, 540, 430, 560, 70, -.24); c = mix(c, (143, 205, 178), t)
        t, u, v = card(x, y, 580, 520, 450, 580, 74, .12)
        if t:
            c = mix(c, (255, 255, 255), t)
            p, _, _ = card(u, v, 0, -40, 370, 420, 44, 0)
            if p:
                pic = (222, 238, 231)
                pic = mix(pic, (246, 176, 74), min(max(58.5 - math.hypot(u - 80, v + 130), 0), 1))
                pic = mix(pic, (31, 122, 92), min(max(v - 60 + 90*math.cos((u + 60)/95) + .5, 0), 1))
                c = mix(c, pic, p)
        rows += bytes(int(k + .5) for k in c)
def ch(k, d): return struct.pack('>I', len(d)) + k + d + struct.pack('>I', zlib.crc32(k + d))
open(sys.argv[1], 'wb').write(b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', N, N, 8, 2, 0, 0, 0)) + ch(b'IDAT', zlib.compress(bytes(rows), 9)) + ch(b'IEND', b''))
