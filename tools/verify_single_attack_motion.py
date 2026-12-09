"""Capture and audit the single-swing moveset in the released Windows arena."""
import argparse
import gzip
import itertools
import json
import math
import subprocess
import tempfile
from pathlib import Path

from verify_motion_candidate import analyze, probe, run_game
from verify_phase2_windows import digest, extract_release, write_json


LANES = {
    "locomotion": 105, "ground_attack": 80, "held_attack": 96, "combo": 112,
    "special": 97, "special_miss": 85, "air_guard_dodge": 157, "guard_impact": 126,
}
FIRST = "1H_Melee_Attack_Slice_Horizontal"
FOLLOW = "1H_Melee_Attack_Chop"
DIAGONAL = "1H_Melee_Attack_Slice_Diagonal"


def audit(rows, combat_redesign=False):
    lanes = dict(LANES)
    grounding = ["ground_attack", "held_attack", "combo"]
    if combat_redesign:
        lanes["triple"] = 165
        grounding.append("triple")
    expected = {(name, "strike_a_edge"): range(18, 23)
                for name in [*grounding, "special", "special_miss"]}
    expected.update({
        ("combo", "follow_cut_edge"): range(14, 21),
        ("special", "finisher_edge"): range(7, 13),
        ("air_guard_dodge", "air_cut_edge"): range(16, 23) if combat_redesign else range(3, 12),
    })
    if combat_redesign:
        expected["triple", "follow_cut_edge"] = range(14, 21)
        expected["triple", "third_cut_edge"] = range(20, 27)
    landing = "air_land" if combat_redesign else "land"
    checks, stats = analyze(rows, lanes, expected, landing_recovery=landing)
    cases = {name: [r for r in rows if r["case"] == name] for name in lanes}
    details = {}

    for name in [*grounding, "special", "special_miss"]:
        lane = cases[name]
        events = [(r["step"], e) for r in lane for e in r["events"] if e["actor"] == "player"]
        details[name] = {
            "inputs": [{"step": s, "intent": e["id"], "pressed": e["pressed"], "input_id": e["input_id"],
                        "logic_frame": e["frame"]} for s, e in events if e["kind"] == "input"],
            "consumed": [{"step": s, "intent": e["id"], "input_id": e["input_id"]}
                         for s, e in events if e["kind"] == "input_consume"],
            "swings": [{"step": s, "action": e["behavior"], "frame": e["frame"], "execution": e["execution"]}
                       for s, e in events if e["kind"] == "event" and e["id"] == "swing"],
            "hits": [{"step": r["step"], "segment": e["id"], "damage": e["damage"],
                      "execution": e["source_execution"]}
                     for r in lane for e in r["events"] if e["kind"] == "hit" and e["source"] == "player"],
            "transitions": [{"step": s, "target": e["target"], "frame": e["frame"], "reason": e["reason"]}
                            for s, e in events if e["kind"] == "transition"],
        }

    for name in grounding:
        details_lane = details[name]
        presses = [i for i in details_lane["inputs"] if i["intent"] == "attack" and i["pressed"]]
        releases = [i for i in details_lane["inputs"] if i["intent"] == "attack" and not i["pressed"]]
        counts = {"combo": 2, "triple": 3}.get(name, 1)
        consumed = [i for i in details_lane["consumed"] if i["intent"] == "attack"]
        expected_actions = ["light_attack", "light_follow", "light_third"][:counts]
        attacks = details_lane["swings"]
        hits = details_lane["hits"]
        checks[f"{name}_distinct_press_per_swing_and_damage"] = (
            len(presses) == len(releases) == counts
            and [i["input_id"] for i in presses] == [i["input_id"] for i in consumed]
            and [s["action"] for s in attacks] == expected_actions
            and [s["frame"] for s in attacks] == [18, 14, 20][:counts]
            and [h["segment"] for h in hits] == ["strike_a", "follow_cut", "third_cut"][:counts]
            and [h["damage"] for h in hits] == [8, 13, 18][:counts]
            and [s["execution"] for s in attacks] == [h["execution"] for h in hits]
            and len({s["execution"] for s in attacks}) == counts
            and [t["target"] for t in details_lane["transitions"]] == [*expected_actions, "idle"]
        )
        if name == "held_attack":
            checks["held_through_return_to_idle_without_retriggering"] = (
                len(releases) == 1 and releases[0]["step"] > details_lane["transitions"][-1]["step"]
                and cases[name][-1]["state"]["behavior"] == "idle")
        if name == "combo":
            follow = [t for t in details_lane["transitions"] if t["target"] == "light_follow"]
            checks["second_click_commits_in_recovery_window"] = (
                len(follow) == 1 and len(presses) == 2 and 37 <= presses[1]["logic_frame"] < 54
                and 37 <= follow[0]["frame"] < 54 and presses[1]["step"] == follow[0]["step"])
        if name == "triple":
            third = [t for t in details_lane["transitions"] if t["target"] == "light_third"]
            checks["third_click_commits_in_second_recovery_window"] = (
                len(presses) == 3 and len(third) == 1 and 31 <= third[0]["frame"] < 46
                and presses[2]["step"] == third[0]["step"])

    timing = {}
    actions = [
        ("ground_attack", "light_attack", FIRST, 18, 23, 54),
        ("held_attack", "light_attack", FIRST, 18, 23, 54),
        ("combo", "light_follow", FOLLOW, 14, 21, 46),
    ]
    if combat_redesign:
        actions.append(("triple", "light_third", DIAGONAL, 20, 27, 62))
    for lane_name, action, clip, first_active, first_inactive, total in actions:
        action_rows = [r for r in cases[lane_name]
                       if any(e["kind"] == "frame" and e["actor"] == "player" and e["id"] == action for e in r["events"])]
        frames = [r["anim"]["logic_frame"] for r in action_rows]
        clip_time = [r["anim"]["time"] for r in action_rows]
        motion = {}
        for label, start, stop in (("startup", 0, first_active), ("active", first_active, first_inactive),
                                   ("recovery", first_inactive, total)):
            tips = [r["markers_local"]["sword_tip"] for r in action_rows if start <= r["anim"]["logic_frame"] < stop]
            motion[label] = {"frames": len(tips), "local_tip_travel_m": sum(math.dist(a,b) for a,b in zip(tips,tips[1:]))}
        timing[lane_name] = {"action": action, "clip": clip, "phases": motion}
        checks[f"{lane_name}_full_single_clip_and_moving_startup_recovery"] = (
            frames == list(range(total)) and all(r["anim"]["clip"] == clip for r in action_rows)
            and all(a < b for a, b in zip(clip_time, clip_time[1:]))
            and motion["startup"]["local_tip_travel_m"] > 0.15 and motion["recovery"]["local_tip_travel_m"] > 0.15)
        # The horizontal strike crosses the fighter's centre from left to right.
        # The overhead strike crosses chest height downwards. Count the striking
        # direction only, so the backswing does not appear as a second cut.
        levels = []
        for r in action_rows:
            x, y, _z = r["markers_local"]["sword_tip"]
            levels.append(1.0-y if action == "light_follow" else x)
        crossings = [frame for frame, before, after in zip(frames[1:], levels, levels[1:]) if before < 0 <= after]
        timing[lane_name]["forward_sweep_crossings"] = crossings
        checks[f"{lane_name}_one_measured_strike_crossing"] = (
            len(crossings) == 1 and first_active <= crossings[0] < first_inactive)

    hit, miss = details["special"], details["special_miss"]
    specials = [t for t in hit["transitions"] if t["target"] == "special"]
    checks["finisher_requires_first_cut_hit"] = (
        [h["segment"] for h in hit["hits"]] == ["strike_a", "finisher"]
        and len(specials) == 1 and 37 <= specials[0]["frame"] < 54
        and hit["hits"][0]["step"] < specials[0]["step"] < hit["hits"][1]["step"]
        and not miss["hits"] and [i["intent"] for i in miss["consumed"]] == ["attack"]
        and all(t["target"] != "special" for t in miss["transitions"])
        and any(e["kind"] == "request_rejected" and e["id"] == "finisher" and e["reason"] == "required_hit"
                for r in cases["special_miss"] for e in r["events"]))
    stats["attack_inputs_and_results"] = details
    stats["swing_timing"] = timing
    if combat_redesign:
        air = cases["air_guard_dodge"]
        air_frames = {action: [r for r in air if any(e["actor"] == "player" and e["kind"] == "frame"
                                                     and e["id"] == action for e in r["events"])]
                      for action in ("air_attack", "air_land")}
        cut, land = air_frames["air_attack"], air_frames["air_land"]
        transitions = [(r["step"], e["frame"], e["target"], e["reason"]) for r in air for e in r["events"]
                       if e["actor"] == "player" and e["kind"] == "transition"]
        hit_steps = [r["step"] for r in air for e in r["events"]
                     if e["kind"] == "hit" and e["source"] == "player" and e["id"] == "air_cut"]
        def frames(samples):
            return [r["anim"]["logic_frame"] for r in samples]
        def moving(samples):
            return sum(math.dist(a["markers_local"]["sword_tip"], b["markers_local"]["sword_tip"])
                       for a, b in zip(samples, samples[1:]))
        checks["air_tells_land_and_recovery_on_the_rendered_rig"] = (
            len(cut) > 23 and frames(cut) == list(range(len(cut))) and all(r["anim"]["clip"] == DIAGONAL for r in cut)
            and len(hit_steps) == 1 and hit_steps[0] == cut[16]["step"]
            and moving(cut[:16]) > 0.15 and moving(cut[23:]) > 0.15
            and frames(land) == list(range(20)) and all(r["anim"]["clip"] == "Jump_Land" for r in land)
            and (cut[-1]["step"], len(cut)-1, "air_land", "landing") in transitions
            and (land[-1]["step"], 19, "idle", "natural_end") in transitions
            and land[0]["step"] == cut[-1]["step"]+1
            and moving(land) > 0.15)
        stats["air_to_ground"] = {"air_frames": frames(cut), "air_hit_world_steps": hit_steps,
                                  "land_frames": frames(land), "transitions": transitions,
                                  "windup_tip_travel_m": moving(cut[:16]),
                                  "air_recovery_tip_travel_m": moving(cut[23:]),
                                  "landing_tip_travel_m": moving(land)}
    return checks, stats


CAPTIONS = {
    "locomotion": "自由移动与锁定侧移",
    "ground_attack": "轻点一次左键 · 一次横斩",
    "held_attack": "持续按住左键 · 收势后松手",
    "combo": "收势时再点一次 · 横斩接下劈",
    "triple": "三次点击 · 横斩、下劈、斜斩收尾",
    "special": "首刀命中后按 E · 派生突刺",
    "special_miss": "首刀挥空后按 E · 完成原动作收势",
    "air_guard_dodge": "举盾、起跳、空攻、落地与闪避",
    "guard_impact": "举盾格挡，放下盾后受击",
}


def caption_time(frame):
    seconds, hundredths = divmod(round(100*frame/60), 100)
    return f"{seconds//3600:02d}:{seconds//60%60:02d}:{seconds%60:02d},{hundredths*10:03d}"


def encode_video(movie, rows, work, target):
    # Two startup ticks precede the first captured world step.
    start = 2
    captions = []
    for case, samples in itertools.groupby(rows, key=lambda r: r["case"]):
        for text, segment in itertools.groupby(samples, key=lambda r: scene_caption(case, r)):
            end = start + sum(1 for _ in segment)
            captions.append(f"{len(captions)+1}\n{caption_time(start)} --> {caption_time(end)}\n{text}\n\n")
            start = end
    (work / "captions.srt").write_text("".join(captions), encoding="utf-8")
    subtitles = ("subtitles=captions.srt:force_style='FontName=Microsoft YaHei,FontSize=14,Alignment=8,"
                 "MarginV=7,BorderStyle=3,Outline=1,OutlineColour=&H00605D30,Shadow=0'")
    subprocess.run(["ffmpeg", "-y", "-hide_banner", "-loglevel", "error", "-i", str(movie), "-vf", subtitles,
                    "-an", "-c:v", "libx264", "-preset", "fast", "-crf", "18", "-pix_fmt", "yuv420p",
                    "-movflags", "+faststart", str(target)], cwd=work, check=True, timeout=150)
    stream = probe(target)
    if stream["r_frame_rate"] != "60/1" or not len(rows) <= int(stream["nb_frames"]) <= len(rows)+5:
        raise ValueError(f"Video does not cover the captured timeline: {stream}")
    return {"file": target.name, **stream, "sha256": digest(target)}


def scene_caption(case, row):
    action = row["anim"]["action"]
    if case == "triple":
        return {"light_attack": "第一按 · 横斩", "light_follow": "第二按 · 下劈",
                "light_third": "第三按 · 斜斩收尾"}.get(action, CAPTIONS[case])
    if case == "air_guard_dodge" and action == "air_land":
        return "空攻落地 · 20 帧屈膝收势"
    return CAPTIONS[case]


def main(archive, evidence, combat_redesign=False):
    evidence.mkdir(parents=True, exist_ok=True)
    report = {"candidate_sha256": digest(archive), "passed": False,
              "source": "Unpacked Windows release, fixed 60 Hz; scripted keyboard/mouse events sent to the normal arena input handler."}
    try:
        with tempfile.TemporaryDirectory(prefix="cd-single-swing-") as directory:
            work = Path(directory).resolve()
            release = work / "release"
            release.mkdir()
            exe, _ = extract_release(archive, release)
            movie = work / "motion.avi"
            run_game(exe, work, "motion", ["--disable-vsync", "--resolution", "1152x648", "--write-movie", str(movie)],
                     ["--phase2-check=motion", "--motion-out="+work.as_posix()])
            trace = (work / "pose-steps.jsonl").read_bytes()
            (evidence / "pose-steps.jsonl.gz").write_bytes(gzip.compress(trace, mtime=0))
            rows = list(map(json.loads, trace.splitlines()))
            checks, measures = audit(rows, combat_redesign)
            report.update(checks=checks, measures=measures, world_steps=len(rows))
            filename = "combat-redesign.mp4" if combat_redesign else "single-attack.mp4"
            report["video"] = encode_video(movie, rows, work, evidence / filename)
            report["passed"] = all(checks.values())
    finally:
        write_json(evidence / "motion-results.json", report)
    if not report["passed"]:
        print("Failed motion checks:", [k for k,v in report["checks"].items() if not v])
    return 0 if report["passed"] else 1


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--candidate", required=True, type=Path)
    parser.add_argument("--evidence-dir", required=True, type=Path)
    parser.add_argument("--combat-redesign", action="store_true",
                        help="Verify the three-cut chain and the new airborne attack and landing recovery")
    args = parser.parse_args()
    raise SystemExit(main(args.candidate.resolve(), args.evidence_dir.resolve(), args.combat_redesign))
