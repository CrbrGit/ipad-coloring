#!/usr/bin/env python3
"""Draws the app icon: a flower, half coloured in, like that of the web app. Needs Pillow."""
import math
import pathlib

from PIL import Image, ImageDraw

SET = pathlib.Path(__file__).resolve().parent.parent / "App" / "Assets.xcassets" / "AppIcon.appiconset"
S = 2048  # drawn at double size
C = S / 2
LINE, WIDTH = "#2f3542", 34
PETALS = ["#ff5a5f", "#ff9f1c", "#ffd23f", "#ffffff", "#ffffff", "#ffffff", "#3a86ff", "#9b5de5"]


def ellipse(x, y, a, b, turn, steps=1200):
    points = []
    for i in range(steps + 1):
        t = 2 * math.pi * i / steps
        points.append((x + a * math.cos(t) * math.cos(turn) - b * math.sin(t) * math.sin(turn),
                       y + a * math.cos(t) * math.sin(turn) + b * math.sin(t) * math.cos(turn)))
    return points


icon = Image.new("RGB", (S, S), "#fdfbf6")
draw = ImageDraw.Draw(icon)
shapes = []
for i, colour in enumerate(PETALS):
    turn = math.pi * (2 * i / len(PETALS) - 0.5)
    shapes.append((ellipse(C + math.cos(turn) * 545, C + math.sin(turn) * 545, 335, 205, turn), colour))
shapes.append((ellipse(C, C, 255, 255, 0), "#2a9d8f"))
for shape, colour in shapes:
    draw.polygon(shape, fill=colour)
    # Dots close together: a line of Pillow has nicks where its parts meet.
    for x, y in shape:
        draw.ellipse((x - WIDTH / 2, y - WIDTH / 2, x + WIDTH / 2, y + WIDTH / 2), fill=LINE)
icon.resize((1024, 1024), Image.Resampling.LANCZOS).save(SET / "icon.png", optimize=True)
