"""Turn the editor's numbered SubViewport captures into the two process clips."""
import argparse
import pathlib
import subprocess

def encode(executable, folder, decks, path):
    args = [executable, "-loglevel", "error", "-y", "-f", "image2pipe", "-framerate", "15",
            "-vcodec", "mjpeg", "-i", "-", "-an", "-vf", "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p,fps=30",
            "-c:v", "libx264", "-threads", "5", "-preset", "fast", "-crf", "15", "-pix_fmt", "yuv420p",
            "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-movflags", "+faststart", str(path)]
    with subprocess.Popen(args, stdin=subprocess.PIPE) as child:
        for name in decks:
            deck = folder / name
            previous = ""
            for frame in (deck / "frames.txt").read_text().splitlines():
                if previous != frame:
                    picture = (deck / frame).read_bytes()
                    previous = frame
                child.stdin.write(picture)
        child.stdin.close()
        if child.wait():
            raise SystemExit(f"ffmpeg failed for {path}")

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=pathlib.Path)
    parser.add_argument("destination", type=pathlib.Path)
    parser.add_argument("--ffmpeg", default="ffmpeg")
    options = parser.parse_args()
    options.destination.mkdir(exist_ok=True, parents=True)
    encode(options.ffmpeg, options.source, ["timeline"], options.destination / "combat-timeline.mp4")
    encode(options.ffmpeg, options.source, ["graph", "return"], options.destination / "behavior-graph.mp4")
