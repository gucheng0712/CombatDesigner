#!/usr/bin/env bash
# Run the actual Test, Trace and Timeline on a copy. No game or user assets
# are modified. Each replay starts in a new process with saved resources.
set -euo pipefail
engine=${1:?"usage: bash tools/phase12/check_editor.sh /path/to/godot"}
mkdir -p build/phase12
work=$(mktemp -d "$PWD/build/phase12/editor.XXXXXX")
echo "Editor evidence: $work"
game="$work/combat-designer"
rsync -a --exclude=.godot --exclude=.DS_Store combat-designer/ "$game/"
export HOME="$work/home"
export XDG_CONFIG_HOME="$HOME" XDG_DATA_HOME="$HOME" XDG_CACHE_HOME="$HOME"
mkdir -p "$HOME"

run_godot() {
    local log="$work/$1.log"
    shift
    if ! "$engine" --headless --path "$game" "$@" >"$log" 2>&1 ||
        grep -E '^(SCRIPT ERROR:|ERROR:|FAIL )' "$log"; then
        tail -30 "$log" >&2
        exit 1
    fi
}

export_trace() {
    mkdir "$work/$1"
    run_godot "$1" --fixed-fps 60 --script res://tests/phase12/check_editor.gd \
        -- --release="$2" --out="$work/$1"
    grep '^P12 ' "$work/$1.log"
    grep -q '^P12 EDITOR checks=.* failures=0$' "$work/$1.log"
}

edit_timeline() {
    export TRACE_DIR="$work/$1" NEXT_RELEASE="$2"
    run_godot "edit-$1" --editor --quit-after 75
    grep "^P12 SAVED release=$2 " "$work/edit-$1.log"
}

run_godot import --editor --import
export_trace before 48
run_godot replay --fixed-fps 60 --script res://tests/phase12/check_replay.gd -- --out="$work/before"
grep '^P12 ' "$work/replay.log"
grep -q '^P12 REPLAY checks=.* failures=0$' "$work/replay.log"
plugin="$game/addons/combat_designer/editor/timeline_plugin.gd"
awk '{print} /workspace.behavior_saved.connect\(_sync_graph\)/ {print "\tcall_deferred(\"_check_court\")"}' \
    "$plugin" >"$work/plugin.gd"
cat >>"$work/plugin.gd" <<'GDSCRIPT'

func _choose_guard(menu: MenuButton, id: String) -> void:
	var popup := menu.get_popup()
	for i in range(1,popup.item_count):
		if popup.get_item_text(i) == id:
			popup.index_pressed.emit(i)
			return
	assert(false, "Missing actor " + id)


func _check_court() -> void:
	for i in 15:await get_tree().process_frame
	var g := graph_workspace
	var view := g.trace
	var folder := OS.get_environment("TRACE_DIR")
	var next := OS.get_environment("NEXT_RELEASE").to_int()
	if next == 54:
		for scene: String in ["squad","echo"]:
			assert(view.open_report(folder.path_join(scene+".json")))
			var echo := scene == "echo"
			var foe := "warden" if echo else "captain"
			view.contacts_only.button_pressed = true
			_choose_guard(view.actor_menu,foe)
			_choose_guard(view.target_menu,"player")
			if echo:
				view.filters.segment.text = "bell_echo"
				view.refresh()
			assert(view.rows.item_count > 0)
			view._select(0)
			assert(not view.replay_button.disabled)
			view.replay_button.pressed.emit()
			var p := workspace.preview
			assert(p._recorded, g.status.text)
			assert(p._pose_state.target == foe and p._pose_state.step == view.selected.world_step)
			assert(p.model._court._markers.size() == (2 if echo else 4))
			if echo:assert(p._selected_track == &"emit_echo" and g.selected_node == &"bell")
			else:assert(g.selected_node == &"sweep")
			print("P12 CLIP ",scene," W",p._pose_state.step," track=",p._selected_track)
			p._pair_choice.select(0)
			p._pair_choice.item_selected.emit(0)
			assert(not p._recorded and not p.model._court.visible)
			view.stages.get_popup().index_pressed.emit(0)
			assert(view.filters.world_step.text == "1")
			view._clear_filters()
	assert(view.open_report(folder.path_join("pair.json")))
	view.contacts_only.button_pressed = true
	_choose_guard(view.target_menu,"player")
	for actor: String in ["fist_1", "fist_2"]:
		_choose_guard(view.actor_menu,actor)
		assert(view.rows.item_count > 0)
		for i in view.rows.item_count:
			view._select(i)
			assert(view.selected.actor == actor and view.selected.target_actor == "player")
		view._locate_segment()
		assert(g.selected_node == &"punch" and workspace.preview._selected_track == &"punch_strike")
	view._clear_filters()
	view.contacts_only.button_pressed = true
	assert(view.open_report(folder.path_join("bell.json")))
	_choose_guard(view.actor_menu,"bell_1")
	_choose_guard(view.target_menu,"player")
	assert(view.rows.item_count == 1)
	view._select(0)
	view._locate_segment()
	assert(g.selected_node == &"bell" and workspace.preview._selected_track == &"emit_bell")
	assert(workspace.trial_request().revision == view.selected.revision)
	assert(workspace.trial_request().character_path.ends_with("/bell.tres"))
	await get_tree().process_frame
	var spin := workspace.fields.form.find_child("Field_start_frame",true,false) as SpinBox
	assert(spin and abs(spin.value-next) == 6)
	spin.value = next
	workspace.save_button.pressed.emit()
	workspace._reload()
	var draft := workspace.doc.draft as Def
	assert(draft.tracks.any(func(cast: CDBehaviorTrack):
		return cast.track_id == &"emit_bell" and cast.start_frame == next and cast.end_frame == next+1))
	assert(workspace.trial_request().revision != view.selected.revision)
	view._locate_segment()
	assert(g.status.text.contains(view.selected.revision), "Expected stale Trace warning")
	print("P12 SAVED release=", next, " stale=", view.selected.revision)
GDSCRIPT
mv "$work/plugin.gd" "$plugin"

edit_timeline before 54
export_trace delayed 54
edit_timeline delayed 48
export_trace restored 48
cmp "$work/before/bell.json" "$work/restored/bell.json"
cmp "$work/before/pair.json" "$work/restored/pair.json"
echo "P12 Timeline restored. Both encounter traces match the originals."
