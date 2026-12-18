#!/usr/bin/env bash
# Run at repository root. Exercise the working copy, including unstaged fixes.
set -euo pipefail
engine=${1:?"usage: bash tools/phase11/check_editor.sh /path/to/godot"}
mkdir -p build/phase11
work=$(mktemp -d "$PWD/build/phase11/editor.XXXXXX")
game="$work/combat-designer"
echo "Editor evidence: $work"
rsync -a --exclude=.godot --exclude=.DS_Store combat-designer/ "$game/"
export HOME="$work/home" TRACE_INPUT="$work/before/mage-trace.json"
export XDG_CONFIG_HOME="$HOME" XDG_DATA_HOME="$HOME" XDG_CACHE_HOME="$HOME"
mkdir -p "$HOME"

run_editor_check() {
    local log="$work/$1.log"
    shift
    if ! "$engine" --headless --path "$game" "$@" >"$log" 2>&1 ||
        grep -E '^(SCRIPT ERROR:|ERROR:|FAIL )' "$log"; then
        tail -30 "$log" >&2
        exit 1
    fi
}

export_trace() {
    run_editor_check "$1" --fixed-fps 60 --script res://tests/phase11/mage_final_editor.gd \
        -- --evidence-dir="$work/$1"
    grep '^FINAL_EDITOR checks=.* failures=0$' "$work/$1.log"
}

run_editor_check import --editor --import
export_trace before
plugin="$game/addons/combat_designer/editor/timeline_plugin.gd"
awk '{print} /workspace.behavior_saved.connect\(_sync_graph\)/ {print "\tcall_deferred(\"_accept_mage\")"}' \
    "$plugin" >"$work/plugin.gd"
cat >>"$work/plugin.gd" <<'GDSCRIPT'

# This hook executes in the copied project's real plugin and dock controls.
func _accept_mage() -> void:
	for i in 20: await get_tree().process_frame
	var g := graph_workspace
	g.open_path("res://samples/freestyle/mage.tres")
	var baseline := g.doc.saved_revision
	g.select(&"flare", &"")
	g.open_timeline()
	# Save an actual change to each resource and undo it through a second write.
	for delta in [1, 0]:
		var draft := workspace.doc.snapshot() as Def
		draft.attack_for(&"flare").regions[0].damage = 24 + delta
		workspace.commit("Check flare", draft)
		workspace.save_button.pressed.emit()
		workspace._reload()
		var attack := (workspace.doc.draft as Def).attack_for(&"flare")
		assert(attack.regions[0].damage == 24 + delta, workspace.status.text)
		g.select(&"arc", &"arc_flare")
		g.inspector.fields.priority.value = 33 + delta
		g._apply_btn.pressed.emit()
		assert(g.doc.dirty())
		g._save_btn.pressed.emit()
		assert(not g.doc.dirty(), g.status.text)
		g._reload()
		g.select(&"arc", &"arc_flare")
		assert(g._rule(g.doc.draft).priority == 33 + delta)
		assert(g.diagnostics.item_count == 0)
		assert((g.doc.saved_revision == baseline) == (delta == 0))
		print("P11 RELOAD damage=", attack.regions[0].damage, " priority=", g._rule(g.doc.draft).priority)
		await get_tree().process_frame
	ProjectSettings.set_setting("combat_designer/authoring/trace_file", OS.get_environment("TRACE_INPUT"))
	var view := g.trace
	view.contacts_only.button_pressed = true
	view.load_latest()
	var shots := {}
	var spear := false
	for i in view.rows.item_count:
		view._select(i)
		var row := view.selected
		view._locate_segment()
		var def := (load(row.graph_path) as Graph).node_for(row.source).definition
		assert(g.selected_node == row.source and workspace.doc.path == def.resource_path)
		assert(workspace.preview._selected_track == row.track)
		if row.world_step == 178 and row.source == "sky_spin":
			spear = true
		if row.has("cast_during"):
			var preview := workspace.preview
			preview._pair_choice.select(1)
			preview._pair_choice.item_selected.emit(1)
			var hit := preview._samples.find_custom(func(sample): return sample.step == row.world_step)
			assert(hit > 0 and row.source in preview._samples[hit].hits)
			preview._pair_step.value = hit - 1
			assert(preview.model._pair.bolt.visible)
			preview._pair_step.value = hit
			assert(preview._pose_state.clip == row.cast_during and preview.status.text.contains("命中"))
			shots[row.source] = int(row.world_step)
			print("P11 PAIR ", row.source, " ", preview.status.text)
		if i % 5 == 0: await get_tree().process_frame
	assert(spear and view.rows.item_count == 40)
	assert(shots == {"bolt_earth":182, "bolt_wind":516, "bolt_water":869})
	print("P11 EDITOR contacts=", view.rows.item_count, " shots=", shots.size(), " revision=", baseline)
GDSCRIPT
mv "$work/plugin.gd" "$plugin"
run_editor_check docks --editor --quit-after 90
grep '^P11 ' "$work/docks.log"
grep -q '^P11 EDITOR contacts=40 shots=3 ' "$work/docks.log"

# A separate process must replay the saved resources identically, without cached drafts.
export_trace after
cmp "$TRACE_INPUT" "$work/after/mage-trace.json"
echo "P11 Trace identical before and after editor round trip"
