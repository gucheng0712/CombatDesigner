"""Compare continuous footage from both Windows exports and audit the new rig in the playable scene."""
import argparse
import gzip
import json
import math
import os
import subprocess
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont
from verify_phase2_windows import GODOT_ERROR, digest, extract_release, write_json


def run_game(exe, work, name, options, game_options):
    log = work / f"{name}.log"
    args = [str(exe), "--fixed-fps", "60", "--log-file", str(log), *options, "--", *game_options]
    environment = os.environ | {"APPDATA": str(work / "profile"), "LOCALAPPDATA": str(work / "profile")}
    result = subprocess.run(args, cwd=exe.parent, env=environment, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, timeout=180, check=False)
    text = result.stdout.decode(errors="replace")
    if log.is_file():
        text += log.read_text(encoding="utf-8", errors="replace")
    if result.returncode or GODOT_ERROR.search(text):
        raise RuntimeError(f"{name} exited {result.returncode}\n{text}")


def probe(path):
    result = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
                             "stream=nb_frames,width,height,r_frame_rate", "-of", "json", str(path)],
                            check=True, capture_output=True)
    return json.loads(result.stdout)["streams"][0]


def record(exe, work, name):
    observations = work / name
    observations.mkdir(exist_ok=True)
    movie = work / (name + ".avi")
    run_game(exe, work, name,
             ["--disable-vsync", "--resolution", "1152x648", "--write-movie", str(movie)],
             ["--arena-capture=" + observations.as_posix()])
    info = probe(movie)
    if info["r_frame_rate"] != "60/1" or int(info["nb_frames"]) != 265:
        raise ValueError(f"Unexpected recorded timeline {info}")
    return movie, json.loads((observations / "observations.json").read_text(encoding="utf-8"))


def compare_simulation(old, new):
    if len(old) != 14 or len(new) != len(old):
        raise ValueError("Comparison did not observe both cameras at all checkpoints")
    max_error = 0
    for a, b in zip(old, new):
        if (a["sample"], a["camera"], a["step"]) != (b["sample"], b["camera"], b["step"]):
            raise ValueError("Mismatched camera or step")
        for id_, before in a["actors"].items():
            after = b["actors"][id_]
            if any(before[k] != after[k] for k in before if k != "position"):
                raise ValueError(f"Actor outcome changed at step {a['step']}: {id_}")
            max_error = max(max_error, math.dist(before["position"], after["position"]))
    if max_error > 0.001:
        raise ValueError(f"Actor movement changed by {max_error} m")
    return {"matching_actor_checkpoints": len(old) * 2, "max_position_difference_m": max_error,
            "steps_each_camera": [r["step"] for r in old if r["camera"] == "top"]}


def encode_comparison(old, new, motion, work, output):
    # Entire consecutive frames in both panes. The synchronized slow replay duplicates frames only.
    headers = []
    for slow in (False, True):
        header = Image.new("RGB", (1280, 76), "#152222")
        draw = ImageDraw.Draw(header)
        regular = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 20)
        bold = ImageFont.truetype("C:/Windows/Fonts/msyhbd.ttc", 23)
        draw.text((16, 4), "原版动作", font=bold, fill="#e6e7dc")
        draw.text((656, 4), "新版动作", font=bold, fill="#9ee4d5")
        speed = "半速回看" if slow else "原速"
        draw.text((16, 42), f"{speed}   ·   相同输入与起始位置   ·   连段、起跳、空攻", font=regular, fill="#bfccc6")
        path = work / f"title-{int(slow)}.png"
        header.save(path)
        headers.append(path)
    header = Image.new("RGB", (1280, 76), "#152222")
    draw = ImageDraw.Draw(header)
    draw.text((16, 4), "新版操作复核", font=bold, fill="#9ee4d5")
    draw.text((16, 42), "原速   ·   自由移动、锁定侧移   /   空攻、落地、闪避   /   挡住攻击、松盾受击", font=regular, fill="#bfccc6")
    motion_header = work / "title-motion.png"
    header.save(motion_header)
    def pane(idx):
        return f"[{idx}:v]crop=800:506:176:60,scale=640:404,setsar=1[v{idx}];"
    graph = pane(0) + pane(1) + (
        "[v0][v1]hstack=inputs=2,split=2[body0][body1];"
        "[2:v][body0]vstack=inputs=2:shortest=1,setsar=1,format=yuv420p[normal];"
        "[3:v][body1]vstack=inputs=2:shortest=1,setsar=1,format=yuv420p,setpts=2*PTS[slow];"
        "[4:v]split=3[gamea][gameb][gamec];"
        "[gamea]trim=start_frame=2:end_frame=107,setpts=PTS-STARTPTS[gait];"
        "[gameb]trim=start_frame=198:end_frame=355,setpts=PTS-STARTPTS[air];"
        "[gamec]trim=start_frame=521:end_frame=643,setpts=PTS-STARTPTS[defense];"
        "[gait][air][defense]concat=n=3:v=1:a=0,crop=1024:506:64:60,scale=816:404,setsar=1,"
        "pad=1280:404:(ow-iw)/2:0:color=0x152222[body2];"
        "[5:v][body2]vstack=inputs=2:shortest=1,setsar=1,format=yuv420p[control];"
        "[normal][slow][control]concat=n=3:v=1:a=0,fps=60[out]")
    args = ["ffmpeg", "-y", "-loglevel", "error", "-i", str(old), "-i", str(new)]
    for header in headers:
        args.extend(["-loop", "1", "-framerate", "60", "-i", str(header)])
    args.extend(["-i", str(motion), "-loop", "1", "-framerate", "60", "-i", str(motion_header)])
    args.extend(["-filter_complex", graph, "-map", "[out]", "-an", "-c:v", "libx264",
                 "-crf", "18", "-preset", "fast", "-movflags", "+faststart", str(output)])
    subprocess.run(args, check=True, timeout=150)
    stream = probe(output)
    if int(stream["nb_frames"]) < 1160:
        raise ValueError(f"Comparison output too short: {stream}")
    return stream


def analyze(rows, expected_steps=None, expected_windows=None, *, landing_recovery="land"):
    checks = {}
    stats = {}
    legacy = expected_windows is None
    if expected_steps is None:
        expected_steps = {"locomotion":105, "ground_attack":91, "air_guard_dodge":157,
                          "combo":76, "special":90, "guard_impact":126}
    cases = {name: [r for r in rows if r["case"] == name] for name in expected_steps}
    checks["all_fixed_steps"] = (len(rows) == sum(expected_steps.values()) and all(
        [r["step"] for r in case] == list(range(1, expected_steps[name]+1)) for name, case in cases.items()))

    def executed(row):
        return next((e for e in row["events"] if e["actor"] == "player" and e["kind"] == "frame"), None)

    all_frames = [(r, executed(r)) for r in rows if executed(r)]
    checks["presentation_uses_executed_logic_frame"] = all(
        r["anim"]["action"] == e["id"] and r["anim"]["logic_frame"] == e["frame"] for r, e in all_frames
    )
    raised = [r["player"][1] for r in cases["air_guard_dodge"]]
    kinds = {e["id"] for row, e in all_frames if row["case"] == "air_guard_dodge"}
    expected_air = {"jump", "air_attack", landing_recovery, "guard", "dodge"}
    if landing_recovery == "land":
        expected_air.add("fall")
    checks["jump_attack_landing_dodge_guard" if landing_recovery != "land" else "jump_attack_fall_land_dodge_guard"] = expected_air <= kinds
    checks["air_height_and_recovery"] = max(raised) > 0.5 and cases["air_guard_dodge"][-1]["state"]["behavior"] == "idle"
    stats["jump_peak_foot_height_m"] = max(raised)
    hit_cases = {}
    for name in ("ground_attack", "combo", "special"):
        hit_cases[name] = [(r["step"],e["id"]) for r in cases[name] for e in r["events"]
                           if e["kind"] == "hit" and e["source"] == "player"]
    if legacy:
        checks["both_light_attack_segments_hit"] = {item[1] for item in hit_cases["ground_attack"]} == {"strike_a","strike_b"}
    checks["follow_attack_hits"] = any(item[1] == "follow_cut" for item in hit_cases["combo"])
    checks["conditional_finisher_hits"] = any(item[1] == "finisher" for item in hit_cases["special"])
    stats["hit_steps_and_segments"] = hit_cases
    guard_rows = cases["guard_impact"]
    guard_events = [(r["step"],e["kind"]) for r in guard_rows for e in r["events"]
                    if e["actor"] == "player" and e["kind"] in ("block","hit")]
    guard_clips = {r["anim"]["clip"] for r in guard_rows}
    checks["blocked_then_unguarded_impact_have_distinct_poses"] = (
        {kind for _,kind in guard_events} == {"block","hit"} and {"Block_Hit","Hit_A"} <= guard_clips)
    stats["guard_then_hurt_steps"] = guard_events
    hold_count = 0
    max_drift = 0.0
    root_drift = 0.0
    for case in cases.values():
        for old, new in zip(case, case[1:]):
            if any(e["kind"] == "frozen" and e["actor"] == "player" for e in new["events"]):
                hold_count += 1
                root_drift = max(root_drift, math.dist(old["player"],new["player"]))
                max_drift = max(max_drift, *(math.dist(old["markers_local"][k], new["markers_local"][k])
                                             for k in old["markers_local"]))
    checks["hitstop_holds_measured_joints"] = hold_count >= 6 and max_drift <= 0.0001 and root_drift <= 0.0001
    stats["frozen_samples"] = hold_count
    stats["max_frozen_joint_drift_m"] = max_drift
    stats["max_frozen_body_drift_m"] = root_drift
    move = cases["locomotion"]
    foot_spacing = [tuple(a-b for a,b in zip(r["markers_local"]["right_ankle"],r["markers_local"]["left_ankle"]))
                    for r in move[36:64]]
    gait_swing = max(math.dist(a,b) for a in foot_spacing for b in foot_spacing)
    dist = math.dist(move[35]["player"], move[64]["player"])
    target_dots = []
    for r in move[36:64]:
        x, z = r["foe"][0]-r["player"][0], r["foe"][2]-r["player"][2]
        length = math.hypot(x,z)
        target_dots.append((x*r["facing"][0]+z*r["facing"][2])/length)
    checks["locked_motion_has_measurable_gait"] = all(r["locked"] for r in move[36:64]) and gait_swing > 0.045 and dist > 0.35 and min(target_dots) > 0.95
    stats["locked_movement"] = {"travel_m":dist, "min_facing_dot":min(target_dots), "relative_ankle_swing_m":gait_swing}
    # Separate entity executions before comparing consecutive logic frames. A hit-stop
    # adds world steps but no new animation frames, so its repeated poses do not count.
    expected = expected_windows if expected_windows is not None else {
        ("ground_attack", "strike_a_edge"): range(10, 15),
        ("ground_attack", "strike_b_edge"): range(30, 35),
        ("combo", "strike_a_edge"): range(10, 15),
        ("combo", "follow_cut_edge"): range(6, 13),
        ("special", "strike_a_edge"): range(10, 15),
        ("special", "strike_b_edge"): range(30, 32),  # Frame 31 commits the finisher.
        ("special", "finisher_edge"): range(7, 13),
        ("air_guard_dodge", "air_cut_edge"): range(3, 12),
    }
    windows = {}
    for row in rows:
        for region in row["areas"]:
            event = executed(row)
            if event is None:
                raise ValueError(f"Active region reported without executing a frame at {row['case']} step {row['step']}")
            key = (row["case"], event["execution"], region["region"])
            hand = row["markers_local"]["sword_hand"]
            tip = row["markers_local"]["sword_tip"]
            axis = [b - a for a, b in zip(hand, tip)]
            along = sum((c - p) * d for c, p, d in zip(region["center"], hand, axis)) / sum(d*d for d in axis)
            nearest = [p + min(1.0, max(0.0, along)) * d for p, d in zip(hand, axis)]
            distance = math.dist(nearest, region["center"])
            windows.setdefault(key, []).append((row["step"], event["frame"], tip, distance, region["radius"]))

    checks["every_full_or_interrupted_region_has_expected_logic_frames"] = (
        len(windows) == len(expected)
        and {(name, region) for name, _, region in windows} == set(expected)
        and all([f[1] for f in samples] == list(expected.get((case, region), ()))
                for (case, _, region), samples in windows.items())
    )
    coverage = []
    for (case, execution, region), samples in windows.items():
        travel = [math.dist(a[2], b[2]) for a, b in zip(samples, samples[1:])]
        coverage.append({
            "case": case, "execution": execution, "region": region,
            "logic_frames": [s[1] for s in samples], "world_steps": [s[0] for s in samples],
            "blade_to_center_m": [s[3] for s in samples], "radius_m": samples[0][4],
            "overlapping_samples": sum(s[3] <= s[4] for s in samples),
            "successive_local_tip_motion_m": travel, "total_tip_travel_m": sum(travel),
        })
    checks["blade_overlaps_authored_sphere_on_every_active_frame"] = bool(coverage) and all(
        w["overlapping_samples"] == len(w["logic_frames"]) for w in coverage)
    # A 1.5 cm minimum between advancing action frames rules out holding the entire
    # active window in a single contact pose. The hit-stop check above covers freezes.
    checks["blade_keeps_moving_between_active_logic_frames"] = bool(coverage) and all(
        bool(w["successive_local_tip_motion_m"]) and min(w["successive_local_tip_motion_m"]) > 0.015
        for w in coverage)
    if legacy:
        interrupted = [r for r in cases["special"] if any(e.get("target") == "special" and e["kind"] == "transition"
                                                           for e in r["events"])]
        checks["short_window_ends_at_actual_finisher_commit"] = (
            len(interrupted) == 1 and executed(interrupted[0])["id"] == "light_attack" and executed(interrupted[0])["frame"] == 31
            and any(w["case"] == "special" and w["region"] == "strike_b_edge" and w["world_steps"][-1] == interrupted[0]["step"]
                    for w in coverage))
    stats["active_window_audit"] = {
        "windows": coverage, "total_samples": sum(len(w["logic_frames"]) for w in coverage),
        "overlapping_samples": sum(w["overlapping_samples"] for w in coverage),
        "min_tip_motion_requirement_m": 0.015, "minimum_tested_tip_motion_m": min(
            (d for w in coverage for d in w["successive_local_tip_motion_m"]), default=0.0),
    }
    stats["clips_seen"] = sorted({r["anim"]["clip"] for r in rows})
    return checks, stats


def main(old_archive, new_archive, evidence):
    evidence.mkdir(parents=True, exist_ok=True)
    report = {"baseline_sha256":digest(old_archive), "candidate_sha256":digest(new_archive), "passed":False,
              "source":"Two released game windows with Godot movie writer at 60 fps; pose probe uses constructed inputs."}
    try:
        with tempfile.TemporaryDirectory(prefix="cd-motion-") as tmp:
            work = Path(tmp).resolve()
            movies, checkpoints = [], []
            for name, archive in (("baseline", old_archive), ("candidate", new_archive)):
                release = work / (name + "-release")
                release.mkdir()
                exe, _ = extract_release(archive, release)
                movie, states = record(exe, work, name)
                movies.append(movie)
                checkpoints.append(states)
            report["comparison"] = compare_simulation(*checkpoints)
            pose_movie = work / "pose.avi"
            run_game(exe, work, "pose", ["--disable-vsync", "--resolution", "1152x648", "--write-movie", str(pose_movie)],
                     ["--phase2-check=motion","--motion-out="+work.as_posix()])
            trace = (work / "pose-steps.jsonl").read_bytes()
            (evidence / "pose-steps.jsonl.gz").write_bytes(gzip.compress(trace,mtime=0))
            checks, measures = analyze([json.loads(line) for line in trace.splitlines()])
            report["checks"], report["measures"] = checks, measures
            clip = evidence / "animation-comparison.mp4"
            report["video"] = {"file":clip.name, **encode_comparison(*movies,pose_movie,work,clip), "sha256":digest(clip)}
            report["passed"] = all(checks.values())
    finally:
        write_json(evidence / "motion-results.json", report)
    print(json.dumps(report,ensure_ascii=True,indent=2))
    return 0 if report["passed"] else 1


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--baseline",required=True,type=Path)
    p.add_argument("--candidate",required=True,type=Path)
    p.add_argument("--evidence-dir",required=True,type=Path)
    a = p.parse_args()
    raise SystemExit(main(a.baseline.resolve(),a.candidate.resolve(),a.evidence_dir.resolve()))
