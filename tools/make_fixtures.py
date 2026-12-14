#!/usr/bin/env python3
"""生成测试素材 + mpkg 样例封包。

依赖：
    ffmpeg（PATH 里，或 pip install imageio-ffmpeg）
    Pillow（生成 preview.gif）

产物（默认写进 test/fixtures/，已被 .gitignore 忽略）：
    4k60.mp4        3840x2160@60fps 测试片段（验证 4K 播放）
    hd.mp4          1280x720@30fps 小片段（单元测试/快速冒烟）
    preview.gif     320x180 动图封面
    project.json    Wallpaper Engine 风格的工程文件
    hd_sample.mpkg  小封包
    4k_sample.mpkg  4K 封包
"""

from __future__ import annotations

import json
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FIXTURES = ROOT / "test" / "fixtures"
sys.path.insert(0, str(ROOT / "tools"))


def ffmpeg_exe() -> str:
    found = shutil.which("ffmpeg")
    if found:
        return found
    try:
        import imageio_ffmpeg

        return imageio_ffmpeg.get_ffmpeg_exe()
    except Exception as exc:  # pragma: no cover
        raise SystemExit(f"找不到 ffmpeg：{exc}")


def run(cmd: list[str]) -> None:
    print("$", " ".join(cmd))
    subprocess.run(cmd, check=True)


def make_video(ffmpeg: str, out: Path, size: str, fps: int, seconds: int, crf: int) -> None:
    if out.exists():
        print(f"skip {out.name} (exists)")
        return
    run(
        [
            ffmpeg,
            "-hide_banner",
            "-loglevel",
            "error",
            "-y",
            "-f",
            "lavfi",
            "-i",
            f"testsrc2=size={size}:rate={fps}",
            "-f",
            "lavfi",
            "-i",
            f"sine=frequency=440:sample_rate=48000",
            "-t",
            str(seconds),
            "-c:v",
            "libx264",
            "-preset",
            "veryfast",
            "-crf",
            str(crf),
            "-pix_fmt",
            "yuv420p",
            "-g",
            str(fps * 2),
            "-c:a",
            "aac",
            "-b:a",
            "128k",
            "-movflags",
            "+faststart",
            str(out),
        ]
    )


def make_gif(out: Path) -> None:
    if out.exists():
        print(f"skip {out.name} (exists)")
        return
    from PIL import Image, ImageDraw

    frames = []
    for i in range(24):
        img = Image.new("RGB", (320, 180), (16, 18, 20))
        draw = ImageDraw.Draw(img)
        x = int((320 - 80) * (i / 23))
        draw.rounded_rectangle([x, 60, x + 80, 120], radius=12, fill=(61, 220, 151))
        draw.text((10, 10), f"mpkg preview {i:02d}", fill=(220, 220, 220))
        frames.append(img)
    frames[0].save(out, save_all=True, append_images=frames[1:], duration=80, loop=0)


def main() -> int:
    from make_mpkg import pack  # 复用同一套打包实现

    FIXTURES.mkdir(parents=True, exist_ok=True)
    ffmpeg = ffmpeg_exe()

    # 三档分辨率：1080p / 2K(2560x1440) / 4K(3840x2160)，统一 60fps 便于对比 4K 负载。
    make_video(ffmpeg, FIXTURES / "hd.mp4", "1280x720", 30, 8, 28)
    make_video(ffmpeg, FIXTURES / "1080p60.mp4", "1920x1080", 60, 10, 26)
    make_video(ffmpeg, FIXTURES / "2k60.mp4", "2560x1440", 60, 10, 24)
    make_video(ffmpeg, FIXTURES / "4k60.mp4", "3840x2160", 60, 10, 23)
    make_gif(FIXTURES / "preview.gif")

    project = {
        "title": "mpkg Player 测试壁纸",
        "type": "video",
        "file": "wallpaper.mp4",
        "preview": "preview.gif",
        "description": "<p>由 tools/make_fixtures.py 生成的测试封包</p>",
        "tags": ["test"],
    }
    (FIXTURES / "project.json").write_text(
        json.dumps(project, ensure_ascii=False, indent=2), encoding="utf-8"
    )

    for video, name in (
        ("hd.mp4", "hd_sample.mpkg"),
        ("1080p60.mp4", "1080p_sample.mpkg"),
        ("2k60.mp4", "2k_sample.mpkg"),
        ("4k60.mp4", "4k_sample.mpkg"),
    ):
        staged = FIXTURES / "wallpaper.mp4"
        shutil.copyfile(FIXTURES / video, staged)
        pack(FIXTURES / name, [staged, FIXTURES / "project.json", FIXTURES / "preview.gif"])
        staged.unlink()

    print("fixtures ready in", FIXTURES)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
