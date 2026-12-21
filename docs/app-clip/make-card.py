# -*- coding: utf-8 -*-
"""앱 클립 카드 그림 1800x1200 — 앱 아이콘의 두 냄비(토마토빛 큰 고리 · 노란 작은 고리)가 함께 돌고,
그 아래 두 줄의 시간 막대가 나란히 흐른다. '그사이에' 한 화면. 글자는 넣지 않는다(제목 · 부제는 iOS 가 그린다).
다시 만들기: python3 docs/app-clip/make-card.py"""
from pathlib import Path
from PIL import Image, ImageDraw

S, W, H = 2, 1800, 1200
BG = (245, 245, 247)
TOMATO, MUSTARD, GREEN, TRACK = (201, 58, 32), (245, 176, 26), (42, 143, 79), (229, 229, 234)

img = Image.new("RGB", (W * S, H * S), BG)
d = ImageDraw.Draw(img)


def ring(cx, cy, r, width, color, sweep):
    box = [(cx - r) * S, (cy - r) * S, (cx + r) * S, (cy + r) * S]
    d.ellipse(box, outline=TRACK, width=width * S)
    d.arc(box, -90, -90 + 360 * sweep, fill=color, width=width * S)


ring(720, 470, 270, 84, TOMATO, 0.72)
ring(1170, 560, 170, 64, MUSTARD, 0.45)


def bar(x0, x1, y, color):
    h = 44
    d.rounded_rectangle([x0 * S, (y - h / 2) * S, x1 * S, (y + h / 2) * S], radius=h / 2 * S, fill=color)


# 시간 막대: 냄비 둘은 함께 돌고, 손(초록)은 그 사이사이에
for y in (900, 970, 1040):
    bar(300, 1500, y, TRACK)
bar(300, 1120, 900, TOMATO)
bar(640, 1380, 970, MUSTARD)
bar(300, 560, 1040, GREEN)
bar(760, 940, 1040, GREEN)
bar(1180, 1320, 1040, GREEN)

img.resize((W, H), Image.LANCZOS).save(Path(__file__).with_name("card.png"))
