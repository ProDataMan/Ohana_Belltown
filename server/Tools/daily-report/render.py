#!/usr/bin/env python3
"""Turn a daily report JSON (DailyReport.swift) into a portrait video.

    python3 render.py report.json OUTDIR --voice en_US-lessac-medium.onnx
        [--ffmpeg PATH] [--images PUBLIC_DIR]

Writes OUTDIR/report.mp4 (720x1280, H.264 + AAC, 30 fps; laid out at 1080x1920), report.mp3 (the
narration alone) and poster.jpg. Each slide lasts as long as its narration
plus a short pause. Bars grow, numbers count up, and Yoshi bounces in, all
in the first second or so of a slide. After that the frame stays still and
is written again unchanged, which keeps rendering fast.

Exit code 0 on success; any failure prints the reason to stderr and exits 1.
"""
import argparse
import io
import json
import math
import os
import re
import shutil
import subprocess
import sys
import tempfile
import wave
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

W, H, FPS = 1080, 1920, 30
HERE = Path(__file__).resolve().parent
ASSETS = HERE / "assets"

PAPER = (251, 246, 238)
PANEL = (255, 255, 255)
BORDER = (236, 225, 211)
INK = (36, 27, 46)
MUTED = (107, 95, 117)
PINK = (255, 47, 143)
PINK_TEXT = (220, 0, 102)
PURPLE = (75, 46, 131)
PURPLE_BRIGHT = (143, 95, 214)
GOLD = (217, 134, 15)
GREEN = (22, 128, 61)

# Spoken-friendly spellings for words the voice gets wrong.
SAY = [
    (r"\bA hui hou\b", "Ah hoo-ee hoe"),
    (r"\ba hui hou\b", "ah hoo-ee hoe"),
    (r"\bnabeyaki\b", "nah-beh-yah-kee"),
    (r"\bNabeyaki\b", "Nah-beh-yah-kee"),
    (r"\bnabe\b", "nah-beh"),
    (r"\bChowNow\b", "Chow Now"),
    (r"\b([RB])(\d)\b", r"\1-\2"),
    (r"\bYosh\b", "Yohsh"),
    (r"\bQR\b", "Q R"),
    (r"\bOhana\b", "Oh-hah-nah"),
    (r"\bMahalo\b", "Mah-hah-low"),
    (r"\bmusubi", "moo-soo-bee"),
    (r"\bMusubi", "Moo-soo-bee"),
]


def fail(message):
    print(message, file=sys.stderr)
    sys.exit(1)


# ---------- fonts and drawing helpers ----------

_fonts = {}


def font(size, kind="body", weight="Regular"):
    key = (size, kind, weight)
    if key not in _fonts:
        if kind == "display":
            f = ImageFont.truetype(str(ASSETS / "fonts" / "Bungee-Regular.ttf"), size)
        else:
            f = ImageFont.truetype(str(ASSETS / "fonts" / "NunitoSans.ttf"), size)
            try:
                f.set_variation_by_name(weight)
            except Exception:
                pass
        _fonts[key] = f
    return _fonts[key]


def ease(t):
    t = max(0.0, min(1.0, t))
    return 1 - (1 - t) ** 3


def bounce(t):
    t = max(0.0, min(1.0, t))
    return 1 - abs(math.cos(t * math.pi * 2.5)) * (1 - t) ** 2


EMOJI = re.compile("[\U0001F000-\U0001FAFF\u2600-\u27BF\uFE0F\u200D]")


def plain(text):
    """Without emoji: the fonts and the voice have none."""
    return re.sub(r"\s+", " ", EMOJI.sub("", str(text))).strip()


def wrap(draw, text, f, width):
    lines, line = [], ""
    for word in plain(text).split():
        trial = f"{line} {word}".strip()
        if draw.textlength(trial, font=f) <= width or not line:
            line = trial
        else:
            lines.append(line)
            line = word
    if line:
        lines.append(line)
    return lines


def text_block(draw, xy, text, f, width, fill=INK, spacing=1.25, max_lines=None):
    x, y = xy
    lines = wrap(draw, text, f, width)
    if max_lines and len(lines) > max_lines:
        lines = lines[:max_lines]
        lines[-1] = lines[-1].rstrip(".,") + "…"
    height = int(f.size * spacing)
    for line in lines:
        draw.text((x, y), line, font=f, fill=fill)
        y += height
    return y


def rounded(draw, box, fill, outline=None, radius=28, width=3):
    draw.rounded_rectangle(box, radius=radius, fill=fill, outline=outline, width=width)


def count_up(value, t):
    """'$1,234.50' at t=0.5 -> '$617.25', keeping the prefix and decimals."""
    match = re.search(r"-?[\d,]*\.?\d+", value or "")
    if not match:
        return value
    raw = match.group(0)
    decimals = len(raw.split(".")[1]) if "." in raw else 0
    number = float(raw.replace(",", "")) * ease(t)
    shown = f"{number:,.{decimals}f}" if "," in raw or abs(number) >= 1000 else f"{number:.{decimals}f}"
    return value[: match.start()] + shown + value[match.end():]


_images = {}


def load_image(path, size, circle=False):
    key = (str(path), size, circle)
    if key in _images:
        return _images[key]
    image = None
    try:
        if path and Path(path).exists():
            im = Image.open(path).convert("RGBA")
            side = min(im.size)
            left, top = (im.width - side) // 2, (im.height - side) // 2
            im = im.crop((left, top, left + side, top + side)).resize((size, size), Image.LANCZOS)
            if circle:
                mask = Image.new("L", (size, size), 0)
                ImageDraw.Draw(mask).ellipse((0, 0, size, size), fill=255)
                im.putalpha(mask)
            image = im
    except Exception:
        image = None
    _images[key] = image
    return image


_yoshi = None


def yoshi(height):
    global _yoshi
    if _yoshi is None:
        _yoshi = Image.open(ASSETS / "yoshi.png").convert("RGBA")
    ratio = height / _yoshi.height
    return _yoshi.resize((int(_yoshi.width * ratio), height), Image.LANCZOS)


# ---------- the frame ----------

class Renderer:
    def __init__(self, report, images_dir):
        self.r = report
        self.images_dir = Path(images_dir) if images_dir else None
        self.slides = report["slides"]

    def dish_image(self, site_path, size, circle=True):
        if not site_path or not self.images_dir:
            return None
        return load_image(self.images_dir / site_path.lstrip("/"), size, circle)

    def frame(self, index, t):
        """Slide `index` at `t` seconds in."""
        slide = self.slides[index]
        im = Image.new("RGB", (W, H), PAPER)
        d = ImageDraw.Draw(im)
        self.header(im, d)
        # Title slides in.
        p = ease(t / 0.45)
        title_x = int(-600 + 670 * p)
        d.text((title_x, 300), slide["title"].upper(), font=font(66, "display"), fill=PURPLE)
        d.rectangle((70, 392, 70 + int(220 * p), 400), fill=PINK)
        getattr(self, "slide_" + slide["kind"], self.slide_text)(im, d, slide, t)
        self.caption(d, slide["narration"], t)
        self.progress(d, index)
        return im

    def header(self, im, d):
        band = Image.new("RGB", (W, 230), PINK)
        bd = ImageDraw.Draw(band)
        for x in range(W):
            mix = x / W
            color = tuple(int(PINK[i] * (1 - mix) + PURPLE[i] * mix) for i in range(3))
            bd.line((x, 0, x, 230), fill=color)
        im.paste(band, (0, 0))
        d.text((70, 52), "OHANA DAILY", font=font(64, "display"), fill=(255, 255, 255))
        d.text((72, 140), self.r["dayLabel"], font=font(44, weight="Bold"), fill=(255, 240, 248))

    def caption(self, d, text, t):
        top = 1540
        rounded(d, (50, top, W - 50, H - 110), fill=(255, 255, 255), outline=BORDER, radius=30)
        f = font(36, weight="SemiBold")
        text_block(d, (86, top + 30), text, f, W - 172, fill=INK, spacing=1.3, max_lines=6)

    def progress(self, d, index):
        n = len(self.slides)
        gap, left, right = 10, 70, W - 70
        width = (right - left - gap * (n - 1)) / n
        for i in range(n):
            x0 = left + i * (width + gap)
            d.rounded_rectangle((x0, H - 72, x0 + width, H - 60), radius=6, fill=PINK if i <= index else BORDER)
        d.text((70, H - 52), "ohanasushigrill.com", font=font(28, weight="Bold"), fill=MUTED)

    # ----- slide kinds -----

    def slide_text(self, im, d, slide, t):
        pass

    def slide_glance(self, im, d, slide, t):
        stats = self.r["glance"][:8]
        cols, card_w, card_h, gap = 2, 455, 230, 30
        for i, stat in enumerate(stats):
            local = (t - 0.25 - i * 0.12) / 0.6
            if local <= 0:
                continue
            row, col = divmod(i, cols)
            x = 70 + col * (card_w + gap)
            y = 450 + row * (card_h + gap) + int(40 * (1 - ease(local)))
            rounded(d, (x, y, x + card_w, y + card_h), fill=PANEL, outline=BORDER)
            d.text((x + 30, y + 24), stat["label"], font=font(32, weight="Bold"), fill=MUTED)
            d.text((x + 30, y + 66), count_up(stat["value"], local), font=font(76, "display"), fill=INK)
            change = stat.get("change")
            line = " · ".join(p for p in [stat.get("previous"), change if change and change != "same" else None] if p)
            if line:
                color = GREEN if change and change.startswith("+") else PINK_TEXT if change and change.startswith("-") else MUTED
                d.text((x + 30, y + 172), line, font=font(28, weight="Bold"), fill=color)
        notes = self.r.get("notes") or []
        if notes and t > 1.2:
            y = 450 + ((len(stats) + 1) // 2) * (card_h + gap)
            for note in notes[:2]:
                d.text((70, y), "• " + note, font=font(32, weight="SemiBold"), fill=GOLD)
                y += 48

    def bar_chart(self, d, box, bars, t, highlight=None, value_fmt=str):
        x0, y0, x1, y1 = box
        if not bars:
            return
        top = max(b["count"] for b in bars) or 1
        n = len(bars)
        slot = (x1 - x0) / n
        bar_w = max(8, slot * 0.7)
        base = y1 - 50
        for i, b in enumerate(bars):
            local = ease((t - 0.3 - i * 0.03) / 0.7)
            height = (base - y0 - 40) * (b["count"] / top) * local
            bx = x0 + i * slot + (slot - bar_w) / 2
            color = PINK if highlight is not None and b["hour"] == highlight else PURPLE_BRIGHT
            if b["count"] > 0:
                d.rounded_rectangle((bx, base - max(height, 6), bx + bar_w, base), radius=8, fill=color)
                if local > 0.95:
                    label = value_fmt(b["count"])
                    tw = d.textlength(label, font=font(26, weight="Bold"))
                    d.text((bx + bar_w / 2 - tw / 2, base - height - 36), label, font=font(26, weight="Bold"), fill=INK)
            if i % 2 == 0 or n <= 12:
                lw = d.textlength(b["label"], font=font(24, weight="Bold"))
                d.text((bx + bar_w / 2 - lw / 2, base + 12), b["label"], font=font(24, weight="Bold"), fill=MUTED)

    def slide_hours(self, im, d, slide, t):
        tickets = self.r.get("ticketsByHour") or []
        bars = tickets or self.r.get("qrByHour") or []
        peak = max(bars, key=lambda b: b["count"]) if bars else None
        source = "Tickets opened by hour" if tickets else "QR menu visits by hour"
        d.text((70, 450), source, font=font(38, weight="Bold"), fill=INK)
        rounded(d, (50, 520, W - 50, 1180), fill=PANEL, outline=BORDER)
        self.bar_chart(d, (80, 560, W - 80, 1170), bars, t, highlight=peak["hour"] if peak else None)
        if self.r.get("peakHourLabel") and t > 1.0:
            d.text((70, 1220), f"Peak: {self.r['peakHourLabel']}", font=font(64, "display"), fill=PINK_TEXT)

    def h_bars(self, d, top, dishes, t, value_fmt=None, max_rows=5):
        dishes = dishes[:max_rows]
        if not dishes:
            return top
        biggest = max(x["count"] for x in dishes) or 1
        y = top
        for i, dish in enumerate(dishes):
            local = ease((t - 0.35 - i * 0.12) / 0.6)
            image = self.dish_image(dish.get("image"), 96)
            x = 70
            if image is not None:
                im_alpha = image
                self._paste.paste(im_alpha, (x, y), im_alpha)
            x_text = x + 116
            d.text((x_text, y), plain(dish["name"]), font=font(36, weight="Bold"), fill=INK)
            bar_max = W - 70 - x_text - 10
            length = max(10, bar_max * dish["count"] / biggest * local)
            d.rounded_rectangle((x_text, y + 52, x_text + length, y + 80), radius=12, fill=PINK if i == 0 else PURPLE_BRIGHT)
            if local > 0.9:
                d.text((x_text, y + 86), dish["detail"], font=font(26, weight="SemiBold"), fill=MUTED)
            y += 148
        return y

    def slide_dishes(self, im, d, slide, t):
        self._paste = im
        ordered, viewed = self.r.get("topOrdered") or [], self.r.get("topViewed") or []
        y = 450
        if ordered:
            d.text((70, y), "Top sellers", font=font(38, weight="Bold"), fill=INK)
            y = self.h_bars(d, y + 64, ordered, t, max_rows=3 if viewed else 5)
            y += 10
        if viewed:
            d.text((70, y), "Most opened on the QR menu", font=font(38, weight="Bold"), fill=INK)
            y = self.h_bars(d, y + 64, viewed, t - (0.4 if ordered else 0), max_rows=3 if ordered else 5)
        rising = self.r.get("rising") or []
        if rising and t > 1.4 and y < 1440:
            d.text((70, y + 10), "On the rise: " + ", ".join(r["name"] for r in rising), font=font(34, weight="Bold"), fill=GREEN)

    def slide_stock(self, im, d, slide, t):
        self._paste = im
        d.text((70, 450), "Fastest movers, last 7 days", font=font(38, weight="Bold"), fill=INK)
        self.h_bars(d, 520, self.r.get("stockUp") or [], t, max_rows=6)

    def chips(self, d, top, labels, t, color=PURPLE, delay=0.3):
        x, y = 70, top
        f = font(34, weight="Bold")
        for i, label in enumerate(labels):
            if t < delay + i * 0.1:
                break
            width = d.textlength(label, font=f) + 56
            if x + width > W - 70:
                x, y = 70, y + 86
            rounded(d, (x, y, x + width, y + 68), fill=PANEL, outline=color, radius=34)
            d.text((x + 28, y + 12), label, font=f, fill=color)
            x += width + 18
        return y + 86

    def slide_rotation(self, im, d, slide, t):
        y = 450
        rotation = self.r.get("rotation") or []
        if rotation:
            d.text((70, y), "Not opened or ordered in 14 days", font=font(38, weight="Bold"), fill=INK)
            y = self.chips(d, y + 70, rotation, t) + 30
        no_photo = self.r.get("noPhotoViewed") or []
        if no_photo:
            d.text((70, y), "Getting looks, but no photo", font=font(38, weight="Bold"), fill=INK)
            self.chips(d, y + 70, no_photo, t, color=GOLD, delay=0.8)

    def slide_missed(self, im, d, slide, t):
        y = 450
        searches = self.r.get("emptySearches") or []
        if searches:
            d.text((70, y), "Searched for, found nothing (7 days)", font=font(38, weight="Bold"), fill=INK)
            y = self.chips(d, y + 70, [f"“{s['label']}” ×{s['count']}" for s in searches], t, color=PINK_TEXT) + 30
        quiet = self.r.get("quietTables") or []
        if quiet:
            d.text((70, y), f"No scans all week: {len(quiet)} tables", font=font(38, weight="Bold"), fill=INK)
            self.chips(d, y + 70, quiet[:14], t, color=MUTED, delay=0.8)

    def slide_mood(self, im, d, slide, t):
        mood = self.r["mood"]
        y = 470
        if mood.get("averageRating"):
            stars = mood["averageRating"]
            shown = stars * ease((t - 0.3) / 0.8)
            for i in range(5):
                cx = 140 + i * 160
                fill = GOLD if shown >= i + 0.5 else BORDER
                self.star(d, cx, y + 80, 64, fill)
            d.text((70, y + 190), f"{stars:.1f} stars from {mood['feedbackCount']} feedback", font=font(44, weight="Bold"), fill=INK)
            y += 300
        elif mood.get("feedbackCount"):
            d.text((70, y), f"{mood['feedbackCount']} feedback, no ratings", font=font(44, weight="Bold"), fill=INK)
            y += 100
        if mood.get("reviewPromptShown"):
            rounded(d, (50, y, W - 50, y + 260), fill=PANEL, outline=BORDER)
            d.text((90, y + 30), "Google review card (7 days)", font=font(36, weight="Bold"), fill=MUTED)
            d.text((90, y + 90), f"{count_up(str(mood['reviewPromptShown']), (t - 0.5) / 0.6)} shown", font=font(64, "display"), fill=INK)
            d.text((560, y + 90), f"{count_up(str(mood['reviewPromptTapped']), (t - 0.7) / 0.6)} tapped", font=font(64, "display"), fill=PINK_TEXT)
            y += 300
        help_ = mood.get("help")
        if help_:
            rounded(d, (50, y, W - 50, y + 260), fill=PANEL, outline=BORDER)
            d.text((90, y + 30), "Asked from the table", font=font(36, weight="Bold"), fill=MUTED)
            d.text((90, y + 90), f"{count_up(str(help_.get('requests', 0)), (t - 0.9) / 0.6)} asked", font=font(64, "display"), fill=INK)
            if help_.get("medianMinutes") is not None:
                d.text((560, y + 30), "Time to Done", font=font(36, weight="Bold"), fill=MUTED)
                d.text((560, y + 90), f"{max(1, round(help_['medianMinutes']))} min", font=font(64, "display"), fill=PINK_TEXT)
            if help_.get("unhappyAlerts"):
                d.text((90, y + 190), f"Unhappy heads-ups: {help_['unhappyAlerts']} ({help_.get('unhappyHandled', 0)} visited)", font=font(34, weight="Bold"), fill=INK)

    @staticmethod
    def star(d, cx, cy, r, fill):
        points = []
        for k in range(10):
            angle = -math.pi / 2 + k * math.pi / 5
            radius = r if k % 2 == 0 else r * 0.45
            points.append((cx + radius * math.cos(angle), cy + radius * math.sin(angle)))
        d.polygon(points, fill=fill)

    def yoshi_at(self, im, height, x, base_y, t, delay=0.2):
        """Yoshi rises from below `base_y`, then settles with a little bounce."""
        if t < delay:
            return
        rise = ease((t - delay) / 0.5)
        hop = math.sin(min(1.0, (t - delay) / 1.2) * math.pi * 3) * 24 * (1 - min(1.0, (t - delay) / 1.2))
        figure = yoshi(height)
        top = int(base_y - height * rise - abs(hop))
        region = figure.crop((0, 0, figure.width, max(1, base_y - top)))
        im.paste(region, (x, top), region)

    def slide_special(self, im, d, slide, t):
        special = self.r.get("special") or {}
        # Speech bubble.
        if t > 0.5:
            box = (60, 450, W - 60, 900)
            rounded(d, box, fill=PANEL, outline=PINK, radius=40, width=5)
            d.polygon([(260, 900), (330, 900), (250, 980)], fill=PANEL, outline=PINK)
            d.line((262, 902, 328, 902), fill=PANEL, width=6)
            y = text_block(d, (100, 490), special.get("title", ""), font(52, "display"), W - 200 - 200, fill=PINK_TEXT, spacing=1.15, max_lines=3)
            text_block(d, (100, y + 20), special.get("reason", ""), font(34, weight="SemiBold"), W - 200 - 200, fill=INK, max_lines=6)
            image = self.dish_image(special.get("image"), 200)
            if image is not None:
                im.paste(image, (W - 60 - 230, 490), image)
        self.yoshi_at(im, 560, 70, 1530, t)

    def slide_ahead(self, im, d, slide, t):
        y = 450
        if self.r.get("todayHours"):
            d.text((70, y), self.r["todayHours"], font=font(38, weight="Bold"), fill=INK)
            y += 70
        deals = self.r.get("todayDeals") or []
        if deals:
            y = self.chips(d, y, [deal.split(":")[0] for deal in deals], t, color=PINK_TEXT, delay=0.2) + 10
        today = (self.r.get("ahead") or [{}])[0]
        if today.get("parties"):
            d.text((70, y), f"{today['label']}: {today['parties']} bookings, {today['covers']} guests", font=font(38, weight="Bold"), fill=INK)
            rounded(d, (50, y + 60, W - 50, y + 480), fill=PANEL, outline=BORDER)
            self.bar_chart(d, (80, y + 90, W - 80, y + 470), today.get("byHour") or [], t)
            y += 510
        parties = self.r.get("largeParties") or []
        if parties:
            d.text((70, y), "Large parties", font=font(38, weight="Bold"), fill=INK)
            self.chips(d, y + 64, [f"{p['size']} guests · {p['when']}" for p in parties], t, color=PURPLE, delay=0.9)

    def slide_outro(self, im, d, slide, t):
        p = ease((t - 0.2) / 0.6)
        for text, f, y in [("A HUI HOU!", font(110, "display"), 560 + int(60 * (1 - p))),
                           ("Numbers are written out", font(40, weight="Bold"), 720),
                           ("under the video.", font(40, weight="Bold"), 774)]:
            d.text(((W - d.textlength(text, font=f)) / 2, y), text, font=f, fill=PINK_TEXT if y < 700 else MUTED)
        self.yoshi_at(im, 620, W // 2 - 230, 1530, t, delay=0.4)


# ---------- audio ----------

MAX_PHRASE = 55  # characters; the speech model's memory grows with phrase length


def phrases(text):
    """Split narration into short phrases: sentences, then long sentences at
    commas. Returns (phrase, pause seconds after it)."""
    out = []
    for sentence in re.split(r"(?<=[.!?])\s+", text.strip()):
        if not sentence:
            continue
        parts = re.split(r"(?<=,)\s+", sentence) if len(sentence) > MAX_PHRASE else [sentence]
        chunk = ""
        for part in parts:
            if chunk and len(chunk) + 1 + len(part) > MAX_PHRASE:
                out.append((chunk, 0.12))
                chunk = part
            else:
                chunk = f"{chunk} {part}".strip()
        if chunk:
            out.append((chunk, 0.3))
    if out:
        out[-1] = (out[-1][0], 0.0)
    return out


def speak(voice, text):
    text = plain(text)
    for pattern, repl in SAY:
        text = re.sub(pattern, repl, text)
    rate, pcm = None, bytearray()
    for phrase, pause in phrases(text):
        buf = io.BytesIO()
        with wave.open(buf, "wb") as w:
            voice.synthesize_wav(phrase, w, syn_config=SPEAK_CONFIG)
        buf.seek(0)
        with wave.open(buf, "rb") as r:
            rate = r.getframerate()
            pcm += r.readframes(r.getnframes())
        pcm += bytes(int(rate * pause) * 2)
    return rate or 22050, bytes(pcm)


SPEAK_CONFIG = None
OUT_W, OUT_H = 720, 1280  # encoded size; frames are laid out at 1080x1920


def narrate(report, voice_path, wav_path):
    """Speak every slide into one WAV; return each slide's length in seconds.

    Runs in its own process (see main), so the speech model's memory is
    handed back before the video is encoded: the server has 0.5 GB in all.
    """
    global SPEAK_CONFIG
    import onnxruntime

    original_options = onnxruntime.SessionOptions

    def one_thread_options():
        # One thread and no memory arena: onnxruntime otherwise starts a
        # thread per host core and spins them, burning CPU the container
        # doesn't have.
        options = original_options()
        options.intra_op_num_threads = 1
        options.inter_op_num_threads = 1
        options.enable_cpu_mem_arena = False
        options.enable_mem_pattern = False
        return options

    onnxruntime.SessionOptions = one_thread_options
    try:
        from piper_tts import PiperVoice
        from piper_tts.config import SynthesisConfig
    except ImportError:
        try:
            from piper import PiperVoice
            from piper.config import SynthesisConfig
        except ImportError:
            fail("piper-tts is not installed")
    voice = PiperVoice.load(voice_path)
    SPEAK_CONFIG = SynthesisConfig(length_scale=1.05)
    rate, durations = None, []
    with wave.open(str(wav_path), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        for slide in report["slides"]:
            clip_rate, frames = speak(voice, slide["narration"])
            if rate is None:
                rate = clip_rate
                out.setframerate(rate)
            lead, tail = int(rate * 0.4) * 2, int(rate * 0.7) * 2
            out.writeframes(bytes(lead) + frames + bytes(tail))
            durations.append((lead + len(frames) + tail) / 2 / rate)
    return durations


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("report")
    parser.add_argument("outdir")
    parser.add_argument("--voice", required=True)
    parser.add_argument("--ffmpeg", default=None)
    parser.add_argument("--images", default=None)
    parser.add_argument("--narrate-to", default=None, help=argparse.SUPPRESS)
    args = parser.parse_args()

    if not Path(args.voice).exists():
        fail(f"voice model not found: {args.voice}")
    try:
        report = json.loads(Path(args.report).read_text())
    except Exception as error:
        fail(f"could not read report: {error}")
    if not report.get("slides"):
        fail("report has no slides")

    if args.narrate_to:
        durations = narrate(report, args.voice, Path(args.narrate_to) / "narration.wav")
        (Path(args.narrate_to) / "durations.json").write_text(json.dumps(durations))
        return

    ffmpeg = args.ffmpeg or shutil.which("ffmpeg")
    if not ffmpeg:
        fail("ffmpeg not found")
    out = Path(args.outdir)
    out.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory() as tmp:
        spoken = subprocess.run(
            [sys.executable, str(Path(__file__).resolve()), args.report, args.outdir, "--voice", args.voice, "--narrate-to", tmp],
            capture_output=True, text=True,
            # Hand freed memory straight back to the system between phrases.
            env={**os.environ, "MALLOC_ARENA_MAX": "1", "MALLOC_TRIM_THRESHOLD_": "0"},
        )
        if spoken.returncode != 0:
            fail("narration failed: " + spoken.stderr.strip()[-400:])
        wav_path = Path(tmp) / "narration.wav"
        durations = json.loads((Path(tmp) / "durations.json").read_text())

        renderer = Renderer(report, args.images)
        # Picture first, on its own: with the audio as a second input,
        # ffmpeg queues raw frames while it lines the two up, which took
        # ~600 MB. The sound is added in a second, copy-only pass.
        silent_tmp = Path(tmp) / "picture.mp4"
        video_tmp = out / "report.tmp.mp4"
        encoder = subprocess.Popen(
            [ffmpeg, "-y", "-loglevel", "error", "-threads", "1",
             "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{OUT_W}x{OUT_H}", "-r", str(FPS), "-i", "-",
             "-c:v", "libx264", "-preset", "veryfast", "-crf", "26", "-pix_fmt", "yuv420p",
             "-x264-params", "threads=1:rc-lookahead=10", str(silent_tmp)],
            stdin=subprocess.PIPE,
        )
        poster = None
        animate_for = 2.2  # seconds of motion at the start of each slide
        try:
            for index, seconds in enumerate(durations):
                total = int(round(seconds * FPS))
                still = None
                for n in range(total):
                    t = n / FPS
                    if t < animate_for or still is None:
                        frame = renderer.frame(index, t)
                        data = frame.resize((OUT_W, OUT_H), Image.BILINEAR).tobytes()
                        if t >= animate_for:
                            still = data
                        if index == 0 and poster is None and t >= animate_for - 0.05:
                            poster = frame
                    else:
                        data = still
                    encoder.stdin.write(data)
        except BrokenPipeError:
            pass
        finally:
            encoder.stdin.close()
        if encoder.wait() != 0:
            fail("ffmpeg failed to encode the video")
        muxed = subprocess.run(
            [ffmpeg, "-y", "-loglevel", "error", "-threads", "1", "-i", str(silent_tmp), "-i", str(wav_path),
             "-c:v", "copy", "-c:a", "aac", "-b:a", "96k", "-shortest", "-movflags", "+faststart", str(video_tmp)]
        )
        if muxed.returncode != 0:
            fail("ffmpeg failed to add the narration to the video")
        video_tmp.replace(out / "report.mp4")

        mp3 = subprocess.run(
            [ffmpeg, "-y", "-loglevel", "error", "-i", str(wav_path), "-c:a", "libmp3lame", "-b:a", "96k", str(out / "report.mp3")]
        )
        if mp3.returncode != 0:
            fail("ffmpeg failed to encode the MP3")
    (poster or renderer.frame(0, 3.0)).convert("RGB").resize((OUT_W, OUT_H), Image.LANCZOS).save(out / "poster.jpg", quality=85)
    print(json.dumps({"seconds": round(sum(durations), 1), "slides": len(durations)}))


if __name__ == "__main__":
    main()
