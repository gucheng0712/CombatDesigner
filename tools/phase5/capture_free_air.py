"""Record two real free-air runs from a release PCK, then annotate the second playback."""

import hashlib
import json
import shutil
import subprocess
import tempfile
from pathlib import Path
from zipfile import ZipFile

from verify_air_lift_packs import ENGINE, EVIDENCE

DRIVER = Path(__file__).with_name("free_air_trial.gd").resolve()
ARCHIVE = EVIDENCE / "candidate/windows/CombatDesigner-phase5-win64.zip"
OUT = EVIDENCE / "free-air"


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest().upper()


def record(temp, case, pack):
    folder = temp / case
    movie = temp / (case + ".avi")
    args = [
        str(ENGINE),
        "--main-pack",
        str(pack),
        "--fixed-fps",
        "60",
        "--resolution",
        "1152x648",
        "--disable-vsync",
        "--write-movie",
        str(movie),
        "--script",
        str(DRIVER),
        "--quit-after",
        "280",
        "--",
        "--case=" + case,
        "--out=" + folder.as_posix(),
    ]
    subprocess.run(args, cwd=temp, timeout=100, check=True)
    data = json.loads((folder / "verification.json").read_bytes())
    case_data = data["cases"][case]
    assert data["passed"] and len(case_data["hits"]) == 9
    assert json.loads((folder / (case + ".json")).read_bytes()) == json.loads(
        (OUT / "source" / (case + ".json")).read_bytes()
    )
    return case_data


def caption(label, x, tint="white", size=24, start=0, end=250):
    return (
        f"drawtext=fontfile=ui.ttc:text='{label}':fontsize={size}:fontcolor={tint}:x={x}:y=671:"
        f"enable='between(n,{start},{end})'"
    )


def render(temp, delay):
    # The movie starts with a setup frame. Key labels persist until the next press.
    bar = "pad=1152:720:0:0:color=0x101b24"
    first = [
        bar,
        caption("自由空战     /     快速连斩", 34),
        caption("原速     ·     两次踩敌", 858, "0x74e0cd"),
    ]
    second = [bar, caption("停顿突刺     /     半速回放", 34)]
    labels = [
        "锁定",
        "挑空",
        "追击",
        "横斩",
        "停顿突刺",
        "踩敌",
        "横斩",
        "斜掠",
        "踩敌",
        "横斩",
        "斜掠",
        "回锋",
        "下砸",
    ]
    buttons = delay["buttons"]
    for index, ((step, key), action) in enumerate(zip(buttons, labels, strict=True)):
        until = buttons[index + 1][0] - 1 if index + 1 < len(buttons) else 226
        key = {"Space": "空格", "LMB": "左键"}.get(key, key)
        second.append(
            caption(
                f"{key}    {action}",
                504,
                "0xffc880" if action in ("踩敌", "停顿突刺", "下砸") else "0x74e0cd",
                26,
                step,
                until,
            )
        )
    second.append(caption("稍停", 939, "0xffc880", 24, 54, 67))
    second.append(caption("已落地", 504, "0xc6d1dc", 24, 227))
    filters = (
        "[0:v]"
        + ",".join(first)
        + ",setpts=PTS-STARTPTS[a];[1:v]"
        + ",".join(second)
        + ",setpts=2*(PTS-STARTPTS),fps=60[b];[a][b]concat=n=2:v=1:a=0,format=yuv420p[v]"
    )
    shutil.copyfile("C:/Windows/Fonts/msyhbd.ttc", temp / "ui.ttc")
    subprocess.run(
        [
            "ffmpeg",
            "-loglevel",
            "error",
            "-y",
            "-i",
            "deep_chain.avi",
            "-i",
            "deep_delay.avi",
            "-filter_complex",
            filters,
            "-map",
            "[v]",
            "-an",
            "-c:v",
            "libx264",
            "-crf",
            "17",
            "-movflags",
            "+faststart",
            str(OUT / "nine-hits.mp4"),
        ],
        cwd=temp,
        check=True,
    )


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="free-air-") as work:
        base = Path(work)
        with ZipFile(ARCHIVE) as package:
            pck = Path(package.extract("CombatDesigner.pck", base))
        runs = {name: record(base, name, pck) for name in ("deep_chain", "deep_delay")}
        render(base, runs["deep_delay"])
        proof = {
            "archive_sha256": digest(ARCHIVE),
            "pck_sha256": digest(pck),
            "cases": runs,
            "method": "Godot movie writer, original PCK, 60Hz injected inputs, 1x then 0.5x playback",
            "movie_sha256": digest(OUT / "nine-hits.mp4"),
            "passed": True,
        }
        (OUT / "movie.json").write_text(
            json.dumps(proof, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
        )
