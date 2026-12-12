"""Check that the release, evidence and source snapshot describe the same candidate."""
import argparse
import gzip
import hashlib
import json
from pathlib import Path
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[2]


def read(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest().upper()


def check_air(folder, source_folder):
    """Validate the actual release step records, including the first input after recovery."""
    routes = read(folder/"air-results.json")["routes"]
    source = read(source_folder/"air-results.json")
    if not source["passed"] or source["routes"] != routes:
        return False
    hints = {"guard":"挑空被格挡，无法追击", "miss":"挑空未命中", "height":"挑空未命中",
             "dead_target":"目标已失效", "lost_lock":"Q 重新锁定目标", "landed_target":"目标已落地"}
    landings = {"recovery":(49, "land", 112), "continue":(49, "air_first", 112),
                "special_land":(49, "air_land", 112), "continue_second":(None, "air_second", 150)}
    expected = set(hints) | set(landings) | {"normal","third_camera","air_whiff","cancel","late"}
    if set(routes) != expected:
        return False
    for name, route in routes.items():
        with gzip.open(folder/(name+".json.gz"), "rt", encoding="utf-8-sig") as stream:
            rows = json.load(stream)
        with gzip.open(source_folder/(name+".json.gz"), "rt", encoding="utf-8-sig") as stream:
            if json.load(stream) != rows:
                return False
        if [r["step"] for r in rows] != list(range(1,166)):
            return False
        if route["hint_step_25"] != hints.get(name, "E 追击") or route["false_prompts"]:
            return False
        if name in hints and "chase" in route["commits"]:
            return False
        if name in ("normal", "third_camera", "continue_second"):
            # Check the authored lift during the actual wind-up, including the
            # last frame before impact. Do not pin natural contact to the old arc.
            windup = rows[63:76]
            heights = [r["actors"]["player"]["position"][1] for r in windup]
            if (not all(r["actors"]["player"]["behavior"] == "air_second" for r in windup)
                    or not any(event["kind"] == "hit" and event["id"] == "second_cut"
                               for event in windup[-1]["events"])
                    or heights[-1] - heights[0] < .2
                    or any(after < before for before, after in zip(heights, heights[1:]))):
                return False
            if any(r["actors"]["player"]["position"][1] != heights[-1] for r in rows[76:79]):
                return False
        if name in landings:
            step, action, restart = landings[name]
            if name == "continue_second":
                step = next((r["step"] for r in rows[76:] if not r["player_airborne"]), None)
                if step is None or step != route["landing_step"] or step >= restart:
                    return False
                if not any(r["actors"]["player"]["behavior"] == "air_land" for r in rows[step:restart-1]):
                    return False
            if (not rows[step-2]["player_airborne"] or rows[step-1]["player_airborne"] or
                    rows[step-1]["actors"]["player"]["behavior"] != action or
                    rows[restart-2]["actors"]["player"]["behavior"] != "idle" or
                    rows[restart-2]["player_airborne"] or
                    rows[restart-1]["actors"]["player"]["behavior"] != "launcher" or
                    any(r["actors"]["player"]["behavior"] == "fall" and not r["player_airborne"] for r in rows)):
                return False
    return routes["normal"]["hits"] == ["lift","first_cut","second_cut"]


def check_free_air(folder, pck_digest):
    source, pack = folder/"source", folder/"pack"
    trial = read(pack/"comparison.json")
    movie = read(folder/"movie.json")
    window = read(folder/"playable/verification.json")
    release = read(folder/"windows/verification.json")
    summary = read(source/"verification.json")
    pace = read(source/"pace.json")
    with ZipFile(folder/"playable/window-recordings.zip") as captures:
        trace = captures.read(window["session"] + "/graph-trace.json")
    if (not summary["passed"] or summary != read(pack/"verification.json")
            or len(summary["cases"]) != 20 or not all(trial["checks"].values())
            or trial["driver_sha256"] != digest(Path(__file__).with_name("free_air_trial.gd"))
            or trial["pck_sha256"] != pck_digest or movie["pck_sha256"] != pck_digest
            or movie["movie_sha256"] != digest(folder/"nine-hits.mp4")
            or not pace["passed"] or not all(pace["checks"].values()) or pace != read(pack/"pace.json")
            or not window["chain"]["passed"] or len(window["chain"]["hits"]) != 5
            or json.loads(trace)["graph_path"] != "res://samples/phase5/free_air/free_graph.tres"
            or window["graph_sha256"] != hashlib.sha256(trace).hexdigest().upper()):
        return False
    lengths = {name:case["steps"] for name, case in summary["cases"].items()}
    if digest(folder/"windows/window-recordings.zip") != release["recording_sha256"]:
        return False
    lengths["pace-steps"] = pace["physical_ticks"]
    for name, length in lengths.items():
        rows = read(source/(name+".json"))
        if len(rows) != length or rows != read(pack/(name+".json")):
            return False
    for name, branch in (("deep_chain", "second_cut"), ("deep_delay", "delay_cut")):
        case = summary["cases"][name]
        native = release["cases"][name]
        if (not native["passed"] or not all(native["checks"].values())
                or [h[1] for h in native["hits"]] != [h[1] for h in case["hits"]]):
            return False
        if (not case["passed"] or not all(case["checks"].values()) or case != movie["cases"][name]
                or len(case["hits"]) != 9 or case["hits"][2][1] != branch or case["hits"][-1][1] != "slam_cut"
                or len(case["jump_steps"]) != 2 or len(case["reprise_lift"]) != 2
                or any(r["rise_m"] <= 0 or r["hit_velocity_y"] <= 0 for r in case["reprise_lift"])):
            return False
    return True


def check(e):
    win = e/"candidate/windows"
    build = read(win/"export-result.json")
    signature = digest(win/build["archive_name"])
    proofs = {}
    for file in ("candidate/comparison.json", "new-scenes/verification.json", "playable/verification.json",
                 "poses/pose-query-profile.json", "animation-editor/recorded-path.json",
                 "repairs/poses/packaged-bindings.json", "candidate/integration/package-check.json",
                 "free-air/playable/verification.json", "free-air/pack/comparison.json", "free-air/movie.json",
                 "free-air/windows/verification.json"):
        report = read(e/file)
        proofs[file] = report["passed"] and report["archive_sha256"].upper() == signature
    for file in ("baseline/comparison.json", "motion/timing.json", "motion/velocity.json", "motion/root-motion.json",
                 "motion/extracted-motion.json", "motion/forced-interrupt.json", "legacy/actor-schedule.json",
                 "new-scenes/air/air-results.json", "air/authoring.json",
                 "air/located-window.json", "air/mixed-wall.json", "new-scenes/mixed/air-results.json", "new-scenes/poses/results.json",
                 "animation-editor/edit.json", "animation-editor/cold.json", "animation-editor/edited-query.json",
                 "legacy/verification.json", "reuse/manifest.json", "reuse/air-chain.json",
                 "repairs/editor/verification.json", "repairs/editor/impact-menu.json", "repairs/editor/air-fields.json",
                 "repairs/poses/bindings.json", "repairs/core/motion/results.json"):
        proofs[file] = read(e/file)["passed"]
    for group in ("air", "mixed"):
        proofs[group+"_landing_and_hints"] = check_air(e/"new-scenes"/group, e/"repairs/core"/group)
    lift = e/"air-lift"
    packs = lift/"timing-packs"
    trial = read(packs/"comparison.json")
    timings = {f"{variant}_{step}" for variant in ("standard","mixed") for step in (56,64,74,77)}
    proofs["air_lift_timing"] = (
        trial["passed"] and trial["after"]["archive_sha256"] == signature
        and trial["before"]["archive_sha256"] == digest(lift/"before"/build["archive_name"])
        and trial["driver_sha256"] == digest(Path(__file__).with_name("verify_air_lift_timing.gd"))
        and set(trial["cases"]) == timings
        and all(digest(packs/side/"timing.json") == trial[side]["report_sha256"] for side in ("before","after"))
        and all(trial["cases"][case]["passed"] and
                read(lift/"timing"/(case+".json")) == read(packs/"after"/(case+".json")) for case in timings))
    for group in ("baseline", "candidate"):
        result = read(e/group/"comparison.json")
        proofs[group+"_complete_replay"] = (len(result["reports"]) == 13 and
            all(v["first_difference"] is None for v in result["reports"].values()) and
            len(result["route_differences"]) == 16 and not any(result["route_differences"].values()))
    for page, count in (("edit",19),("cold",5),("trial",14),("impact-menu",13)):
        data = read(e/"repairs/editor"/(page+".json"))
        proofs["editor_"+page] = data["passed"] and len(data["checks"]) >= count and all(data["checks"].values())
    fields = read(e/"repairs/editor/air-fields.json")
    proofs["air_fields"] = fields["ending"]["passed"] and fields["inheritance"]["passed"]
    impact = {row["name"] for row in read(e/"motion/velocity.json")["checks"] if row["passed"]}
    proofs["impact_modes"] = all("follow-up impact "+name in impact for name in
                                 ("clear","replace","keep","keep_grounded","legacy_zero","legacy_nonzero"))
    bindings = read(e/"repairs/poses/packaged-bindings.json")
    with ZipFile(win/build["archive_name"]) as package:
        pck, = (name for name in package.namelist() if name.endswith(".pck"))
        pck_digest = hashlib.sha256(package.read(pck)).hexdigest().upper()
        proofs["free_air_long_chains"] = check_free_air(e/"free-air", pck_digest)
        proofs["packaged_pose_checks"] = (len(bindings["checks"]) >= 21 and
            all(row["passed"] for row in bindings["checks"]) and
            pck_digest == bindings["pck_sha256"].upper() and
            digest(Path(__file__).with_name("verify_pose_bindings.gd")) == bindings["driver_sha256"].upper())
    actors_path = "new-scenes/air/three-actor.json.gz"
    with gzip.open(e/actors_path, "rt", encoding="utf-8-sig") as stream:
        actors = json.load(stream)
    proofs[actors_path] = actors["passed"] and len(actors["cases"]) == 6
    navigation_path = "air/trace-navigation/trace/observations.json"
    navigation = read(e/navigation_path)["checks"]
    proofs[navigation_path] = len(navigation) == 9 and all(row["pass"] for row in navigation)
    signed_archive = ROOT/"docs/godot/evidence/phase4/signoff/windows/CombatDesigner-phase4-win64.zip"
    proofs["phase4_signoff_archive"] = digest(signed_archive) == read(e/"baseline/comparison.json")["archive_sha256"].upper()
    reuse = read(e/"reuse/manifest.json")
    proofs["second_project_archive"] = digest(e/"reuse"/reuse["archive"]) == reuse["sha256"].upper()
    rows = read(win/"project-files.json")
    release_plugins = {row["path"]: row["sha256"] for row in rows if row["path"].startswith("addons/combat_designer/")}
    with ZipFile(e/"reuse"/reuse["archive"]) as second_project:
        plugin_files = [name for name in second_project.namelist() if name.startswith("addons/combat_designer/") and not name.endswith("/")]
        proofs["second_project_plugin_files"] = bool(plugin_files) and all(
            hashlib.sha256(second_project.read(name)).hexdigest().upper() == release_plugins.get(name) for name in plugin_files)
    delta = [row["path"] for row in rows if not (ROOT/"combat-designer"/row["path"]).is_file() or
             digest(ROOT/"combat-designer"/row["path"]) != row["sha256"]]
    passed = (all(proofs.values()) and signature == build["archive_sha256"] and not delta and
              digest(win/"project-files.json") == build["project_files_sha256"])
    report = {"passed":passed, "archive":build["archive_name"], "archive_sha256":signature,
              "source_files_checked":len(rows), "second_project_plugin_files_checked":len(plugin_files),
              "source_differences":delta, "proofs":proofs}
    (e/"delivery.json").write_text(json.dumps(report, indent=2)+"\n", encoding="utf8")
    print(json.dumps(report, ensure_ascii=False))
    return passed


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--evidence", type=Path, default=ROOT/"docs/godot/evidence/phase5")
    raise SystemExit(0 if check(parser.parse_args().evidence.resolve()) else 1)
