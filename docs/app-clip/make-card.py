# -*- coding: utf-8 -*-
"""앱 클립 카드 그림 1800x1200 — 앱 아이콘과 같은 노란 바탕 · 먹색 틀 · 흰 안내판 · 와이파이 물결.
양옆에 흐린 안내판 둘을 두어 '여러 사람에게 건네는' 느낌만 낸다. 제목 · 부제는 iOS 가 카드 아래에 그린다."""
from pathlib import Path
import math
from PIL import Image, ImageDraw

S, W, H = 2, 1800, 1200
TOP, BOTTOM = (255, 221, 46), (245, 190, 0)          # 아이콘 바탕 그라데이션
INK, FRAME, CARD = (26, 26, 18), (20, 20, 16), (255, 255, 255)
column = Image.new("RGB", (1, H * S))
for y in range(H * S):
    t = y / (H * S - 1)
    column.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(TOP, BOTTOM)))
card = column.resize((W * S, H * S)).convert("RGBA")


def sign(cx, cy, size, alpha):
    """아이콘의 1024 좌표계를 size 크기로 옮겨 그린다 (틀 632 · 안내판 536 · 물결 셋 · 점)."""
    layer = Image.new("RGBA", card.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    k = size / 632 * S
    X = lambda v: (cx * S) + (v - 512) * k
    Y = lambda v: (cy * S) + (v - 512) * k
    a = lambda c: c + (alpha,)
    d.rounded_rectangle([X(196), Y(196), X(828), Y(828)], radius=168 * k, fill=a(FRAME))
    d.rounded_rectangle([X(244), Y(244), X(780), Y(780)], radius=126 * k, fill=a(CARD))
    for r in (88, 160, 232):
        o = r + 22   # PIL 의 arc 굵기는 상자 안쪽으로 자란다 — 선 가운데가 반지름 r 에 오게 상자를 넓힌다
        box = [X(512 - o), Y(622 - o), X(512 + o), Y(622 + o)]
        d.arc(box, start=225, end=315, fill=a(INK), width=round(44 * k))
        for ang in (225, 315):   # 둥근 끝
            px, py = X(512 + r * math.cos(math.radians(ang))), Y(622 + r * math.sin(math.radians(ang)))
            d.ellipse([px - 22 * k, py - 22 * k, px + 22 * k, py + 22 * k], fill=a(INK))
    d.ellipse([X(512 - 38), Y(622 - 38), X(512 + 38), Y(622 + 38)], fill=a(INK))
    card.alpha_composite(layer)


sign(W / 2 - 560, 610, 330, 70)
sign(W / 2 + 560, 610, 330, 70)
sign(W / 2, 600, 560, 255)
card.convert("RGB").resize((W, H), Image.LANCZOS).save(Path(__file__).with_name("card.png"))
