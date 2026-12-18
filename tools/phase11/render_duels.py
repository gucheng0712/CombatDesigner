"""Package three complete 60 Hz MovieWriter runs with their original HUD and audio."""
import argparse
from pathlib import Path
import re
import subprocess


def render(source, role, gain, ffmpeg):
    take = source / role
    log = (take / "shoot.log").read_text()
    if "failures=0" not in log or "ERROR" in log or "FAIL " in log:
        raise ValueError(f"{role} did not pass the playable scene checks")
    start = int(re.search(r"^START (?:\w+ )?(\d+)$", log, re.M)[1])
    last = int(re.search(r"^END (?:[a-z]+ )?(\d+) ", log, re.M)[1])
    # The P10 driver exits on the last presentation tick. Its final submitted
    # frame is one tick earlier than the nominal end of the victory hold.
    frames = last + (90 if role == "mage" else 89)
    movie = source / f"duel-{role}.mp4"
    video = (f"trim=start_frame={start},setpts=PTS-STARTPTS,"
             "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p,setsar=1,"
             "fps=60")
    sound = (f"atrim=start_sample={start*800}:end_sample={(start+frames)*800},"
             f"asetpts=PTS-STARTPTS,volume={gain}dB,afade=t=out:ss={(frames-5)*800}:ns=4000")
    subprocess.run([ffmpeg, "-nostdin", "-v", "error", "-y", "-i", take / "fight.avi",
                    "-vf", video, "-af", sound, "-frames:v", str(frames), "-c:v", "libx264", "-threads", "6", "-preset",
                    "medium", "-crf", "18", "-profile:v", "high", "-r", "60", "-fps_mode", "cfr",
                    "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
                    "-c:a", "aac", "-b:a", "224k", "-movflags", "+faststart", movie], check=True)
    report = subprocess.run([ffmpeg, "-hide_banner", "-xerror", "-nostats", "-i", movie,
                             "-af", "ebur128=peak=true:framelog=verbose", "-f", "null", "-"],
                            capture_output=True, text=True, check=True).stderr
    (take / "av.log").write_text(report)
    decoded = int(re.search(r"frame=\s*(\d+)", report)[1])
    if decoded != frames or "60 fps" not in report or "48000 Hz, stereo" not in report:
        raise ValueError(f"Unexpected stream or duration in {movie}")
    print(role, decoded, "frames", round(decoded / 60, 2), "seconds", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path, help="Directory with mage, iris and assassin takes")
    parser.add_argument("--ffmpeg", default="ffmpeg")
    args = parser.parse_args()
    for name, db in [("mage", -1.9), ("iris", -4.7), ("assassin", -4.4)]:
        render(args.source, name, db, args.ffmpeg)
