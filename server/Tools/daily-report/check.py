#!/usr/bin/env python3
"""Render both fixtures and check the output is a playable portrait video.

    python3 check.py --voice VOICE.onnx [--ffmpeg PATH]

Run by the Docker build, so a broken renderer fails the deploy.
"""
import argparse, re, shutil, subprocess, sys, tempfile
from pathlib import Path

here = Path(__file__).resolve().parent
parser = argparse.ArgumentParser()
parser.add_argument("--voice", required=True)
parser.add_argument("--ffmpeg", default=None)
args = parser.parse_args()
ffmpeg = args.ffmpeg or shutil.which("ffmpeg")

ok = True
for name, low, high in [("sample", 45, 240), ("empty", 3, 60)]:
    with tempfile.TemporaryDirectory() as out:
        cmd = [sys.executable, str(here / "render.py"), str(here / "fixtures" / f"{name}.json"), out, "--voice", args.voice]
        if args.ffmpeg:
            cmd += ["--ffmpeg", args.ffmpeg]
        run = subprocess.run(cmd, capture_output=True, text=True)
        if run.returncode != 0:
            print(f"FAIL {name}: {run.stderr.strip()}"); ok = False; continue
        probe = subprocess.run([ffmpeg, "-hide_banner", "-i", f"{out}/report.mp4"], capture_output=True, text=True).stderr
        duration = re.search(r"Duration: (\d+):(\d+):([\d.]+)", probe)
        seconds = int(duration[1]) * 3600 + int(duration[2]) * 60 + float(duration[3]) if duration else 0
        problems = []
        if "1080x1920" not in probe: problems.append("not 1080x1920")
        if "Audio: aac" not in probe: problems.append("no AAC audio")
        if not low <= seconds <= high: problems.append(f"duration {seconds:.1f}s outside {low}-{high}s")
        for f in ["report.mp3", "poster.jpg"]:
            if not (Path(out) / f).stat().st_size if (Path(out) / f).exists() else True: problems.append(f"missing {f}")
        if problems:
            print(f"FAIL {name}: {', '.join(problems)}"); ok = False
        else:
            print(f"OK {name} ({seconds:.0f}s)")
sys.exit(0 if ok else 1)
