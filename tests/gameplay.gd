extends Node

const PLANT_DEFS := preload("res://data/plants.gd")

var failures: int = 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func prepare(seed_value: int, matched: bool) -> void:
	GameState.new_game()
	GameState.rng_seed = 0
	GameState.rng.seed = seed_value
	GameState.antenna = {"frequency": 0, "amplitude": 0, "phase": 0} if matched else {"frequency": 3, "amplitude": 3, "phase": 3}
	check(GameState.plant(0, "moss"), "Planting moss should succeed")

func _ready() -> void:
	_test_signal_cycle()
	_test_signal_seed_reload_matrix()
	_test_growth_probability_preview()
	_test_species_affinities()
	_test_mixed_species_live_growth_matches_forecasts()
	_test_growth_rng_skips_empty_and_mature_plots()
	_test_mixed_garden_tuning_strategies()
	_test_proposed_tuning_preview()
	_test_partial_and_clamped_tuning_preview()
	_test_mixed_garden_forecast_replay()
	_test_signal_panel_forecast_display()
	# Find a deterministic RNG draw that distinguishes 35% from 85% growth.
	var probe := RandomNumberGenerator.new()
	var seed_value: int = -1
	for candidate in range(1000):
		probe.seed = candidate
		var roll := probe.randf()
		if roll > 0.35 and roll < 0.85:
			seed_value = candidate
			break
	check(seed_value >= 0, "Expected a suitable RNG draw")
	if seed_value >= 0:
		prepare(seed_value, true)
		check(is_equal_approx(GameState.signal_match_strength(), 1.0), "Matched antenna")
		GameState.advance_tick()
		check(GameState.plots[0]["ticks"] == 1, "Matched signal should grow on displayed tick")
		check(GameState.tick == 1, "Tick should advance once")
		prepare(seed_value, false)
		check(is_zero_approx(GameState.signal_match_strength()), "Mismatched antenna")
		GameState.advance_tick()
		check(GameState.plots[0]["ticks"] == 0, "Mismatched signal should not grow on this draw")

	prepare(123456, true)
	GameState.advance_tick()
	var snapshot = JSON.parse_string(JSON.stringify(GameState.to_dict()))
	var expected_state := GameState.rng.state
	var expected_draw := GameState.rng.randf()
	GameState.from_dict(snapshot)
	check(GameState.rng.state == expected_state, "64-bit RNG state must survive JSON round-trip")
	check(is_equal_approx(GameState.rng.randf(), expected_draw), "Next random draw must survive save/load")
	snapshot.erase("rng_state")
	GameState.from_dict(snapshot)
	check(GameState.tick == 1, "Legacy saves must remain readable")
	GameState.new_game()
	var garden = preload("res://scenes/Garden.tscn").instantiate()
	add_child(garden)
	var grid = garden.get_node("Root/CenterPanel/Plots")
	check(grid.get_child_count() == 6, "Garden should contain six plot views")
	var plot = grid.get_child(0)
	check(plot.plant_id == "", "Empty plot should be visible")
	plot.pressed.emit()
	check(GameState.plots[0]["plant_id"] == "moss", "Plot tap should plant selected seed")
	check(plot.plant_id == "moss" and plot.stage == 0, "View should display seed")
	check(plot.tooltip_text.contains("Signal match ") and plot.tooltip_text.contains("Species match "),
		"Plot forecast should explain broadcast and species contributions")
	var expected_growth := int(round(GameState.current_growth_chance(plot.plant_id) * 100.0))
	check(plot.tooltip_text.ends_with("Growth %d%%" % expected_growth),
		"Plot tooltip growth should match the displayed game forecast")
	var expected_signal := int(round(GameState.signal_match_strength() * 100.0))
	var expected_affinity := int(round(GameState.tuning_match(PLANT_DEFS.preferred_signal(plot.plant_id)) * 100.0))
	check(plot.stage_label.text.contains("Signal %d%%" % expected_signal)
		and plot.stage_label.text.contains("Species %d%%" % expected_affinity),
		"Touch-visible plot forecast exposes signal and species contributions")
	GameState.plots[0]["stage"] = 1
	SignalBus.model_changed.emit()
	check(plot.stage == 1 and plot.stage_label.text.begins_with("Sprout · "), "View should display sprout")
	GameState.plots[0]["stage"] = 2
	SignalBus.model_changed.emit()
	check(plot.stage == 2 and plot.stage_label.text == "Ready", "View should display mature plant")
	plot.pressed.emit()
	check(plot.plant_id == "" and GameState.fragments == 1, "Mature plot tap should harvest")
	check(plot.harvest_effect.reward == 1 and plot.harvest_effect.progress == 0.0, "Harvest triggers reward animation")
	check(SceneRouter.back_action(SceneRouter.MENU) == "quit", "Main menu back saves and quits")
	check(SceneRouter.back_action(SceneRouter.JOURNAL) == "menu", "Journal back returns to menu")
	check(SceneRouter.back_action(SceneRouter.SETTINGS) == "menu", "Settings back returns to menu")
	for attempt in range(3):
		SceneRouter.handle_back(garden)
		check(garden.pause_overlay.visible and get_tree().paused, "Back opens and pauses garden")
		SceneRouter.handle_back(garden)
		check(not garden.pause_overlay.visible and not get_tree().paused, "Second back resumes garden")
	garden.menu_button.pressed.emit()
	check(garden.pause_overlay.visible, "Menu button opens pause overlay")
	garden.pause_overlay.resume_button.pressed.emit()
	check(not get_tree().paused, "Resume button unpauses")
	garden.queue_free()
	_test_hybrids()
	_test_all_hybrid_pairs()
	await _test_hybrid_art()
	_test_audio()
	_test_save_recovery()
	_test_research()
	_test_research_archive_journal_idempotency()
	_test_failed_growth_does_not_unlock_research()
	_test_research_backup_recovery()
	_test_full_collection_research_persistence()
	_test_newer_save_protection()
	_test_unknown_species_rejected()
	if failures == 0:
		print("Gameplay regression tests passed")
	get_tree().quit(0 if failures == 0 else 1)

func _test_growth_probability_preview() -> void:
	GameState.new_game()
	GameState.antenna = {"frequency": 3, "amplitude": 3, "phase": 3}
	check(is_equal_approx(GameState.growth_chance_for("moss", -1.0), 0.35), "Malformed low broadcast match keeps baseline chance")
	GameState.antenna = preload("res://data/plants.gd").preferred_signal("moss")
	check(is_equal_approx(GameState.growth_chance_for("moss", 2.0), 0.85), "Malformed high broadcast match is capped at the documented maximum")
	GameState.rng_seed = 0
	GameState.tick = 0
	GameState.antenna = {"frequency": 0, "amplitude": 0, "phase": 0}
	check(is_equal_approx(GameState.current_growth_chance("moss"), 0.85), "Matched signal shows 85% growth chance")
	GameState.antenna = {"frequency": 3, "amplitude": 3, "phase": 3}
	check(is_equal_approx(GameState.current_growth_chance("moss"), 0.35), "Mismatched signal retains 35% baseline chance")
	check(GameState.plant(0, "moss"), "Plant for preview")
	var garden = preload("res://scenes/Garden.tscn").instantiate()
	add_child(garden)
	var growth_label: Label = garden.signal_panel.get_node("VBox/Growth")
	var expected := int(round(GameState.current_growth_chance("moss") * 100.0))
	var target_forecast := int(round(GameState.preview_growth_chance("moss", GameState.current_signal()) * 100.0))
	var original_tick := GameState.tick
	var original_rng := GameState.rng.state
	var next_tuning := GameState.next_signal()
	var next_probability := GameState.preview_growth_chance_at_tick("moss", next_tuning, original_tick + 1)
	var keep_probability := GameState.preview_growth_chance_at_tick("moss", GameState.antenna, original_tick + 1)
	check(GameState.tick == original_tick and GameState.rng.state == original_rng, "Keep and retune forecasts are non-mutating")
	GameState.tick = original_tick + 1
	check(is_equal_approx(next_probability, GameState.preview_growth_chance("moss", next_tuning)), "Future forecast equals the growth rule when that broadcast arrives")
	GameState.tick = original_tick
	var next_forecast := int(round(next_probability * 100.0))
	var keep_forecast := int(round(keep_probability * 100.0))
	var expected_panel := "Plot growth: %d%%\nAt target tuning: %d%%\nNext tick · keep: %d%% / retune: %d%%\nEmpty plots: 5" % [expected, target_forecast, keep_forecast, next_forecast]
	check(growth_label.text.contains("Plot growth: %d%%" % expected) and growth_label.text.contains("\nAt target tuning: %d%%" % target_forecast) and growth_label.text.contains("\nNext tick · keep: %d%% / retune: %d%%" % [keep_forecast, next_forecast]) and growth_label.text.ends_with("\nEmpty plots: 5"), "Signal panel compares keeping current tuning with retuning for the next broadcast")
	var initial_forecast := growth_label.text
	GameState.antenna = preload("res://data/plants.gd").preferred_signal("fern")
	SignalBus.model_changed.emit()
	var tuned_forecast := int(round(GameState.current_growth_chance("moss") * 100.0))
	var tuned_keep_forecast := int(round(GameState.preview_growth_chance_at_tick("moss", GameState.antenna, original_tick + 1) * 100.0))
	check(tuned_forecast != expected, "Tuning change alters the actual plot forecast")
	var tuned_expected_panel := "Plot growth: %d%%\nAt target tuning: %d%%\nNext tick · keep: %d%% / retune: %d%%\nEmpty plots: 5" % [tuned_forecast, target_forecast, tuned_keep_forecast, next_forecast]
	check(growth_label.text.contains("Plot growth: %d%%" % tuned_forecast) and growth_label.text.contains("\nAt target tuning: %d%%" % target_forecast) and growth_label.text.contains("\nNext tick · keep: %d%% / retune: %d%%" % [tuned_keep_forecast, next_forecast]) and growth_label.text.ends_with("\nEmpty plots: 5") and growth_label.text != initial_forecast,
		"Growth forecast refreshes after tuning changes")
	GameState.plots[1] = {"plant_id": "moss", "stage": 2, "ticks": 0}
	SignalBus.model_changed.emit()
	check(growth_label.text.ends_with("\nReady to harvest: 1\nEmpty plots: 4"), "Mixed garden shows harvest count alongside growth odds")
	GameState.plots[1] = {"plant_id": "", "stage": 0, "ticks": 0}
	GameState.plots[0]["stage"] = 2
	SignalBus.model_changed.emit()
	check(growth_label.text == "Harvest mature plants or plant more seeds", "Mature garden with empty plots offers both actions")
	for plot in GameState.plots:
		plot["plant_id"] = "moss"
		plot["stage"] = 2
	SignalBus.model_changed.emit()
	check(growth_label.text == "Harvest mature plants to make room", "Full mature garden shows harvest guidance")
	garden.queue_free()

func _test_signal_cycle() -> void:
	GameState.rng_seed = 17
	GameState.rng.seed = 8675309
	GameState.tick = 0
	var rng_state := GameState.rng.state
	var first := GameState.current_signal()
	var upcoming := GameState.next_signal()
	check(GameState.rng.state == rng_state, "Next-signal preview does not consume gameplay RNG")
	var cycle: Array[Dictionary] = [first]
	for _index in range(1, GameState.SIGNAL_CYCLE.size()):
		GameState.tick += 1
		cycle.append(GameState.current_signal())
	check(GameState.rng.state == rng_state, "Signal forecasts do not consume gameplay RNG")
	check(cycle.size() == 12 and cycle.count(first) == 1, "Broadcast pattern has twelve distinct beats")
	for axis in ["frequency", "amplitude", "phase"]:
		var values: Array[int] = []
		for broadcast in cycle:
			if not values.has(int(broadcast[axis])):
				values.append(int(broadcast[axis]))
		check(values.size() == GameState.ANTENNA_MAX + 1, "%s visits every dial setting" % axis)
	var unique_signals: Array[Dictionary] = []
	for broadcast in cycle:
		if not unique_signals.has(broadcast):
			unique_signals.append(broadcast)
	check(unique_signals.size() == GameState.SIGNAL_CYCLE.size(), "Every broadcast beat has a distinct signal")
	check(cycle[0] != cycle[4], "Broadcast extends beyond the old four-turn cycle")
	GameState.tick = 1
	check(GameState.current_signal() == upcoming, "Next-signal preview becomes current after one turn")
	GameState.tick = 12
	check(GameState.current_signal() == first, "Broadcast repeats deterministically after twelve turns")
	GameState.rng_seed = 18
	GameState.tick = 0
	check(GameState.current_signal() != first, "Save seed selects a reproducible cycle offset")
	var saved_current := GameState.current_signal()
	var saved_next := GameState.next_signal()
	var saved_cycle := GameState.to_dict()
	GameState.rng_seed = 999
	GameState.tick = 7
	GameState.from_dict(saved_cycle)
	check(GameState.current_signal() == saved_current, "Current satellite forecast survives save/load")
	check(GameState.next_signal() == saved_next, "Next satellite forecast survives save/load")

func _test_hybrids() -> void:
	var defs := preload("res://data/plants.gd")
	check(defs.HYBRID_IDS.size() == 6, "Six unique hybrids")
	check(defs.hybrid_of("moss", "fern") == "mist", "Parent order independent")
	check(defs.hybrid_of("fern", "moss") == "mist", "Reverse parent order")
	check(defs.hybrid_of("fern", "fern") == "", "Same species cannot hybridize")
	check(not GameState.adjacent_plots(2).has(3), "No row wrapping")
	var probe := RandomNumberGenerator.new()
	var winning_seed := -1
	for candidate in range(1000):
		probe.seed = candidate
		if probe.randf() < GameState.HYBRID_CHANCE:
			winning_seed = candidate
			break
	check(winning_seed >= 0, "Find deterministic hybrid roll")
	if winning_seed < 0:
		return
	GameState.new_game()
	GameState.plots[0] = {"plant_id": "moss", "stage": 2, "ticks": 0}
	GameState.plots[4] = {"plant_id": "fern", "stage": 2, "ticks": 0}
	GameState.rng.seed = winning_seed
	check(GameState.try_hybrid(0) == "", "Diagonal neighbors do not qualify")
	GameState.plots[1] = {"plant_id": "fern", "stage": 1, "ticks": 0}
	check(GameState.try_hybrid(0) == "", "Immature neighbor does not qualify")
	GameState.plots[1]["stage"] = 2
	GameState.rng.seed = winning_seed
	GameState.harvest(0)
	check(GameState.unlocked_hybrids.has("mist"), "Harvest discovers hybrid")
	check(GameState.unlocked_plants.has("mist"), "Hybrid is plantable")
	check(GameState.fragments == 1, "Harvest retains base reward")
	check(GameState.plant(0, "mist"), "Discovered seed can be planted")
	GameState.plots[0]["stage"] = 2
	GameState.harvest(0)
	check(GameState.fragments == 6, "Hybrid reward applied")
	var saved = JSON.parse_string(JSON.stringify(GameState.to_dict()))
	GameState.new_game()
	GameState.from_dict(saved)
	check(GameState.unlocked_hybrids.has("mist"), "Hybrid survives save round trip")
	var journal = preload("res://scenes/Journal.tscn").instantiate()
	add_child(journal)
	var found := false
	for child in journal.get_node("Root/Scroll/List").get_children():
		if child is Label and child.text.begins_with("Mist"):
			found = true
	check(found, "Journal shows discovered hybrid")
	journal.queue_free()

func _test_hybrid_art() -> void:
	var defs := preload("res://data/plants.gd")
	var art = preload("res://components/PlantArt.gd").new()
	add_child(art)
	art.size = Vector2(96, 96)
	for pid in defs.HYBRID_IDS:
		art.set_plant(pid, 2)
		await get_tree().process_frame
		await get_tree().process_frame
		check(art.plant_id == pid and art.stage == 2, "Hybrid art displays " + pid)
	art.queue_free()

func _test_audio() -> void:
	var synth := preload("res://audio/Soundscape.gd")
	var loop := synth.ambient()
	check(loop.loop_mode == AudioStreamWAV.LOOP_FORWARD, "Ambient audio loops")
	check(loop.data.size() == synth.RATE * 8 * 2, "Ambient PCM sample count")
	check(loop.loop_end == synth.RATE * 8, "Ambient loop endpoint")
	for key in ["tick", "plant", "harvest", "advance", "unlock", "hybrid"]:
		check(AudioManager._sounds.has(key), "Sound is available: " + key)
		var stream: AudioStreamWAV = AudioManager._sounds[key]
		check(stream.data.size() > 0 and stream.mix_rate == synth.RATE, "Generated sound has PCM data")
	var old_master := AudioManager.master_volume
	var old_music := AudioManager.music_volume
	var old_sfx := AudioManager.sfx_volume
	AudioManager.set_master_volume(-1.0)
	check(AudioManager.master_volume == 0.0, "Master volume clamps")
	AudioManager.set_music_volume(0.25)
	AudioManager.set_sfx_volume(0.5)
	var config := ConfigFile.new()
	check(config.load(AudioManager.SETTINGS_PATH) == OK, "Audio preferences persisted")
	check(is_equal_approx(float(config.get_value("audio", "music", -1.0)), 0.25), "Music volume saved")
	check(is_equal_approx(float(config.get_value("audio", "sfx", -1.0)), 0.5), "SFX volume saved")
	AudioManager.set_master_volume(old_master)
	AudioManager.set_music_volume(old_music)
	AudioManager.set_sfx_volume(old_sfx)

func _test_save_recovery() -> void:
	var schema := preload("res://data/SaveSchema.gd")
	SaveManager.reset_game()
	# Backup recovery must preserve the seeded satellite timeline as well as garden data.
	GameState.rng_seed = 7
	GameState.tick = 9
	var expected_signal := GameState.current_signal()
	var expected_next_signal := GameState.next_signal()
	GameState.fragments = 42
	check(SaveManager.save_now(), "Save valid garden")
	GameState.fragments = 99
	check(SaveManager.save_now(), "Rotate validated backup")
	check(SaveManager._write(SaveManager.SAVE_PATH, "{truncated"), "Simulate interrupted write")
	check(SaveManager.load_game(), "Recover valid backup")
	check(GameState.fragments == 42, "Backup restores prior progress")
	check(GameState.current_signal() == expected_signal, "Backup recovery restores the current seeded satellite broadcast")
	check(GameState.next_signal() == expected_next_signal, "Backup recovery restores the next seeded satellite broadcast")
	check(schema.valid(SaveManager._read(SaveManager.SAVE_PATH)), "Recovered primary is valid")
	var malformed := GameState.to_dict()
	malformed.plots[0].stage = 9
	check(not schema.valid(malformed), "Reject invalid growth stage")
	malformed = GameState.to_dict()
	malformed.antenna = []
	check(not schema.valid(malformed), "Reject invalid antenna data")
	# A crash-interrupted temporary save must retain the observatory archive too.
	GameState.unlock_research("first_lock", false)
	GameState.unlock_research("species_resonance", false)
	var temporary_research: Array = GameState.research_unlocked.duplicate()
	var temporary := GameState.to_dict()
	temporary.fragments = 73
	var temporary_tick: int = GameState.tick
	var temporary_signal := GameState.current_signal()
	var temporary_next_signal := GameState.next_signal()
	var temporary_rng_state: int = GameState.rng.state
	var expected_temporary_draw := GameState.rng.randf()
	GameState.rng.state = temporary_rng_state
	check(SaveManager._write(SaveManager.TMP_PATH, JSON.stringify(temporary)), "Prepare complete temporary save")
	check(SaveManager._write(SaveManager.SAVE_PATH, "{}"), "Simulate missing primary data")
	check(SaveManager.load_game(), "Recover complete temporary save")
	check(GameState.fragments == 73, "Temporary progress retained")
	check(GameState.research_unlocked == temporary_research,
		"Temporary recovery retains every committed observatory milestone in archive order")
	check(SaveManager._read(SaveManager.SAVE_PATH).research_unlocked == temporary_research,
		"Promoted temporary save keeps the exact validated research archive")
	check(GameState.tick == temporary_tick, "Temporary recovery retains the exact garden turn")
	check(GameState.current_signal() == temporary_signal and GameState.next_signal() == temporary_next_signal,
		"Temporary recovery retains the deterministic current and next broadcasts")
	check(GameState.rng.state == temporary_rng_state,
		"Temporary recovery restores the exact gameplay RNG state")
	check(is_equal_approx(GameState.rng.randf(), expected_temporary_draw),
		"Temporary recovery preserves the next growth and breeding random draw")
	check(not FileAccess.file_exists(SaveManager.TMP_PATH),
		"Recovered temporary save is promoted out of the temporary path")
	check(SaveManager.recovery_status == "Garden recovered from an earlier save.",
		"Temporary recovery reports that the interrupted save was recovered")
	# A syntactically valid primary with an invalid research archive must not hide a sound backup.
	var expected_archive: Array = GameState.research_unlocked.duplicate()
	GameState.fragments = 74
	check(SaveManager.save_now(), "Persist research archive before testing semantic-corruption recovery")
	GameState.fragments = 75
	check(SaveManager.save_now(), "Rotate the research-bearing primary into the backup")
	var invalid_archive: Dictionary = SaveManager._read(SaveManager.SAVE_PATH).duplicate(true)
	invalid_archive.research_unlocked.append("unknown_milestone")
	check(SaveManager._write(SaveManager.SAVE_PATH, JSON.stringify(invalid_archive)),
		"Install a parseable primary with an invalid research milestone")
	check(not schema.valid(SaveManager._read(SaveManager.SAVE_PATH)),
		"Unknown research milestone makes the primary semantically invalid")
	check(SaveManager.load_game(), "Fall back to the valid research-bearing backup")
	check(GameState.fragments == 74, "Semantic-corruption recovery restores the last valid garden state")
	check(GameState.research_unlocked == expected_archive,
		"Semantic-corruption recovery preserves the exact earned observatory archive")
	check(schema.valid(SaveManager._read(SaveManager.SAVE_PATH)),
		"Recovered primary is rewritten as a valid save after archive recovery")
	check(SaveManager.recovery_status == "Garden recovered from an earlier save.",
		"Semantic-corruption recovery reports its backup source")

	var future := GameState.to_dict()
	future.version = 3
	check(SaveManager._write(SaveManager.SAVE_PATH, JSON.stringify(future)), "Prepare newer version save")
	check(not SaveManager.load_game() and SaveManager.writes_blocked, "Protect newer version save")
	check(not SaveManager.save_now(), "Refuse to overwrite newer version")
	check(SaveManager._read(SaveManager.SAVE_PATH).version == 3, "Newer version retained")
	SaveManager.reset_game()
	check(not SaveManager.writes_blocked and GameState.fragments == 0, "Explicit reset re-enables saving")
	check(not FileAccess.file_exists(SaveManager.BAK_PATH), "Reset removes backup")

func _test_species_affinities() -> void:
	var defs := preload("res://data/plants.gd")
	GameState.new_game()
	GameState.rng_seed = 0
	GameState.tick = 0
	var ids: Array = defs.ALL_IDS + defs.HYBRID_IDS
	var seen: Array = []
	for pid in ids:
		var preferred: Dictionary = defs.preferred_signal(pid)
		check(preferred.size() == 3 and not seen.has(preferred), "Unique affinity: " + pid)
		seen.append(preferred)
		GameState.antenna = preferred.duplicate()
		check(is_equal_approx(GameState.tuning_match(preferred), 1.0), "Perfect affinity: " + pid)
		var best_match := -1.0
		var best_count := 0
		for frequency in range(4):
			for amplitude in range(4):
				for phase in range(4):
					var candidate := {"frequency": frequency, "amplitude": amplitude, "phase": phase}
					var match_strength := GameState.tuning_match_for(preferred, candidate)
					if match_strength > best_match:
						best_match = match_strength
						best_count = 1
					elif is_equal_approx(match_strength, best_match):
						best_count += 1
		check(is_equal_approx(best_match, 1.0) and best_count == 1,
			"Preferred affinity is the unique optimum across all 64 dial combinations: " + pid)
		var opposite := {}
		for axis in preferred:
			opposite[axis] = 3 if int(preferred[axis]) <= 1 else 0
		GameState.antenna = opposite
		check(GameState.tuning_match(preferred) < 0.5, "Distant tuning: " + pid)
		for frequency in range(4):
			for amplitude in range(4):
				for phase in range(4):
					GameState.antenna = {"frequency": frequency, "amplitude": amplitude, "phase": phase}
					var chance := GameState.current_growth_chance(pid)
					check(chance >= 0.35 - 0.00001 and chance <= 0.85 + 0.00001, "Growth remains bounded")
		GameState.tick = 0
		GameState.antenna = preferred.duplicate()
		GameState.plots[0] = {"plant_id": pid, "stage": 0, "ticks": 0}
		GameState.rng.seed = 1234
		var rng_before := GameState.rng.state
		var predicted := GameState.current_growth_chance(pid)
		check(GameState.rng.state == rng_before, "Preview consumes no random draws")
		var expected := GameState.rng.randf() <= predicted
		GameState.rng.state = rng_before
		GameState.advance_tick()
		check((GameState.plots[0]["ticks"] == 1) == expected, "Actual growth matches preview: " + pid)
	GameState.tick = 0
	GameState.antenna = {"frequency": 0, "amplitude": 0, "phase": 0}
	check(GameState.current_growth_chance("moss") > GameState.current_growth_chance("orchid"), "Low tuning favors moss")
	GameState.antenna = {"frequency": 3, "amplitude": 3, "phase": 3}
	check(GameState.current_growth_chance("orchid") > GameState.current_growth_chance("moss"), "High tuning favors orchid")


func _test_mixed_species_live_growth_matches_forecasts() -> void:
	# A mixed garden must resolve each plot with its own species affinity while
	# consuming exactly one growth draw per immature occupied plot.
	var ids: Array = PLANT_DEFS.ALL_IDS + PLANT_DEFS.HYBRID_IDS
	GameState.new_game()
	GameState.rng_seed = 11
	GameState.tick = 3
	GameState.antenna = {"frequency": 1, "amplitude": 2, "phase": 0}
	GameState.rng.seed = 13579
	var probe := RandomNumberGenerator.new()
	probe.seed = 13579
	var expected_growth: Array[bool] = []
	for index in range(GameState.PLOT_COUNT):
		var plant_id: String = str(ids[index])
		GameState.unlock_plant(plant_id)
		GameState.plots[index] = {"plant_id": plant_id, "stage": 0, "ticks": 0}
		var predicted := GameState.current_growth_chance(plant_id)
		expected_growth.append(probe.randf() <= predicted)
	var expected_rng_state := probe.state
	GameState.advance_tick()
	for index in range(GameState.PLOT_COUNT):
		var actual_growth := int(GameState.plots[index]["ticks"]) == 1
		check(actual_growth == expected_growth[index],
			"Mixed plot live growth matches its own forecast: " + str(ids[index]))
	check(GameState.rng.state == expected_rng_state,
		"Mixed garden consumes exactly one growth draw per immature occupied plot")
	check(GameState.tick == 4, "Mixed garden advances the shared broadcast exactly once")

func _test_growth_rng_skips_empty_and_mature_plots() -> void:
	# Only immature occupied plots draw from the persisted growth RNG.
	GameState.new_game()
	GameState.rng_seed = 23
	GameState.tick = 2
	GameState.antenna = {"frequency": 1, "amplitude": 2, "phase": 0}
	GameState.unlock_plant("lily")
	GameState.unlock_plant("orchid")
	GameState.plots[0] = {"plant_id": "moss", "stage": 0, "ticks": 0}
	GameState.plots[1] = {"plant_id": "fern", "stage": 2, "ticks": 1}
	GameState.plots[3] = {"plant_id": "lily", "stage": 1, "ticks": 2}
	GameState.plots[4] = {"plant_id": "orchid", "stage": 2, "ticks": 0}
	GameState.rng.seed = 24680
	var probe := RandomNumberGenerator.new()
	probe.seed = 24680
	var expected_moss := probe.randf() <= GameState.current_growth_chance("moss")
	var expected_lily := probe.randf() <= GameState.current_growth_chance("lily")
	var expected_rng_state := probe.state
	GameState.advance_tick()
	check((int(GameState.plots[0]["ticks"]) == 1) == expected_moss,
		"First immature plot uses the first growth RNG draw")
	check(int(GameState.plots[3]["stage"]) == (2 if expected_lily else 1)
		and int(GameState.plots[3]["ticks"]) == (0 if expected_lily else 2),
		"Second immature plot uses the second growth RNG draw")
	check(GameState.rng.state == expected_rng_state,
		"Empty and mature plots consume no growth RNG draws")
	check(GameState.plots[1] == {"plant_id": "fern", "stage": 2, "ticks": 1},
		"Mature plot remains unchanged during growth resolution")
	check(GameState.plots[4] == {"plant_id": "orchid", "stage": 2, "ticks": 0},
		"Second mature plot remains unchanged during growth resolution")
	check(GameState.plots[2] == {"plant_id": "", "stage": 0, "ticks": 0}
		and GameState.plots[5] == {"plant_id": "", "stage": 0, "ticks": 0},
		"Empty plots remain empty during growth resolution")
	check(GameState.tick == 3, "Mixed occupied and empty garden advances exactly one turn")


func _test_research() -> void:
	var schema := preload("res://data/SaveSchema.gd")
	SaveManager.reset_game()
	GameState.rng_seed = 0
	GameState.antenna = {"frequency": 0, "amplitude": 0, "phase": 0}
	GameState.advance_tick()
	check(not GameState.research_unlocked.has("first_lock"), "Empty garden cannot unlock growth research")
	GameState.tick = 0
	GameState.plant(0, "moss")
	var probe := RandomNumberGenerator.new()
	for candidate in range(1000):
		probe.seed = candidate
		if probe.randf() <= GameState.current_growth_chance("moss"):
			GameState.rng.seed = candidate
			break
	GameState.advance_tick()
	check(GameState.research_unlocked.has("first_lock"), "Matched successful growth unlocks research")
	check(GameState.research_unlocked.has("species_resonance"), "Species-matched successful growth unlocks resonance research")
	GameState.new_game()
	GameState.rng_seed = 0
	GameState.tick = 0
	GameState.unlock_plant("mist")
	GameState.antenna = preload("res://data/plants.gd").preferred_signal("mist")
	check(GameState.plant(0, "mist"), "Plant hybrid for resonance research")
	for candidate in range(1000):
		probe.seed = candidate
		if probe.randf() <= GameState.current_growth_chance("mist"):
			GameState.rng.seed = candidate
			break
	GameState.advance_tick()
	check(GameState.research_unlocked.has("hybrid_resonance"), "Hybrid-matched successful growth unlocks its own archive record")
	GameState.new_game()
	GameState.rng_seed = 0
	GameState.tick = 0
	GameState.unlock_plant("mist")
	GameState.antenna = GameState.current_signal()
	check(GameState.plant(0, "mist"), "Plant hybrid for imperfect-resonance regression")
	var imperfect_chance := GameState.current_growth_chance("mist")
	check(GameState.tuning_match(preload("res://data/plants.gd").preferred_signal("mist")) < 1.0,
		"Broadcast-perfect tuning is not necessarily species-perfect")
	for candidate in range(1000):
		probe.seed = candidate
		if probe.randf() <= imperfect_chance:
			GameState.rng.seed = candidate
			break
	GameState.advance_tick()
	check(GameState.plots[0]["ticks"] == 1, "Broadcast-perfect growth succeeds with imperfect species tuning")
	check(not GameState.research_unlocked.has("species_resonance"),
		"Imperfect species tuning does not unlock species resonance")
	check(not GameState.research_unlocked.has("hybrid_resonance"),
		"Imperfect hybrid tuning does not unlock hybrid resonance")

	GameState.unlock_research("first_lock")
	check(GameState.research_unlocked.count("first_lock") == 1, "Research cannot unlock twice")
	GameState.plots[0]["stage"] = 2
	GameState.plots[0]["ticks"] = 0
	GameState.harvest(0)
	check(GameState.research_unlocked.has("first_harvest"), "Harvest unlocks archive record")
	GameState.unlock_plant("lily")
	GameState.unlock_plant("orchid")
	check(GameState.research_unlocked.has("base_collection"), "Base collection unlocks record")
	var legacy := GameState.to_dict()
	legacy.version = 1
	legacy.erase("research_unlocked")
	if not legacy.unlocked_plants.has("mist"):
		legacy.unlocked_plants.append("mist")
	legacy.unlocked_hybrids.append("mist")
	check(schema.valid(legacy), "Legacy schema remains readable")
	var old_rng := GameState.rng.state
	GameState.from_dict(legacy)
	check(GameState.research_unlocked.has("base_collection") and GameState.research_unlocked.has("first_hybrid") and GameState.research_unlocked.has("first_harvest"), "Migration credits provable milestones")
	check(not GameState.research_unlocked.has("first_lock"), "Migration does not invent past tuning")
	check(GameState.rng.state == old_rng, "Migration preserves RNG")
	var bad := GameState.to_dict()
	bad.research_unlocked.append("unknown")
	check(not schema.valid(bad), "Unknown research ID rejected")
	bad = GameState.to_dict()
	bad.research_unlocked = ["first_lock", "first_lock"]
	check(not schema.valid(bad), "Duplicate research milestones are rejected")
	bad = GameState.to_dict()
	bad.research_unlocked = ["first_lock", 7]
	check(not schema.valid(bad), "Non-string research archive entries are rejected")
	bad = GameState.to_dict()
	bad.research_unlocked = {}
	check(not schema.valid(bad), "Non-array research archive is rejected")
	bad = GameState.to_dict()
	bad.erase("research_unlocked")
	check(not schema.valid(bad), "V2 requires research field")
	check(SaveManager.save_now(), "Save migrated archive")
	var saved_research := GameState.research_unlocked.duplicate()
	GameState.new_game()
	check(SaveManager.load_game(), "Load research save")
	check(GameState.research_unlocked == saved_research, "Research survives disk round trip")
	var journal = preload("res://scenes/Journal.tscn").instantiate()
	add_child(journal)
	var found := false
	for child in journal.get_node("Root/Scroll/List").get_children():
		if child is Label and child.text.begins_with("04 / Something new"):
			found = true
	check(found, "Unlocked narrative appears in journal")
	journal.queue_free()


func _test_proposed_tuning_preview() -> void:
	GameState.new_game()
	GameState.rng_seed = 0
	GameState.tick = 0
	GameState.antenna = {"frequency": 3, "amplitude": 3, "phase": 3}
	check(GameState.plant(0, "moss"), "Plant for proposed tuning")
	var before := JSON.stringify(GameState.to_dict())
	var rng_before := GameState.rng.state
	var proposed := {"frequency": 0, "amplitude": 0, "phase": 0}
	var preview := GameState.preview_growth_chance("moss", proposed)
	check(is_equal_approx(preview, 0.85), "Proposed matched tuning predicts 85 percent")
	check(JSON.stringify(GameState.to_dict()) == before, "Proposed tuning leaves saved state unchanged")
	check(GameState.rng.state == rng_before, "Proposed tuning preserves RNG")
	GameState.antenna = proposed
	check(is_equal_approx(preview, GameState.current_growth_chance("moss")), "Applying proposed tuning matches preview")

func _test_mixed_garden_forecast_replay() -> void:
	GameState.new_game()
	GameState.rng_seed = 0
	GameState.rng.seed = 91827
	GameState.plots[0] = {"plant_id": "moss", "stage": 0, "ticks": 2}
	GameState.plots[2] = {"plant_id": "fern", "stage": 2, "ticks": 0}
	GameState.plots[5] = {"plant_id": "orchid", "stage": 1, "ticks": 2}
	var before := JSON.stringify(GameState.to_dict())
	var probe := RandomNumberGenerator.new()
	probe.state = GameState.rng.state
	var proposed := {"frequency": 3, "amplitude": 2, "phase": 1}
	var moss_grows := probe.randf() <= GameState.preview_growth_chance("moss", proposed)
	var orchid_grows := probe.randf() <= GameState.preview_growth_chance("orchid", proposed)
	check(JSON.stringify(GameState.to_dict()) == before, "Mixed forecast preserves complete garden state")
	GameState.antenna = proposed.duplicate()
	GameState.advance_tick()
	check(GameState.plots[0]["stage"] == (1 if moss_grows else 0), "Moss forecast predicts stage transition")
	check(GameState.plots[5]["stage"] == (2 if orchid_grows else 1), "Orchid forecast predicts maturity")
	check(GameState.plots[2]["stage"] == 2 and GameState.plots[2]["ticks"] == 0, "Mature plot remains unchanged")
	check(GameState.rng.state == probe.state, "Only growing plots consume random draws")

func _test_all_hybrid_pairs() -> void:
	var defs := preload("res://data/plants.gd")
	var probe := RandomNumberGenerator.new()
	var winning_seed := -1
	for candidate in range(1000):
		probe.seed = candidate
		if probe.randf() < GameState.HYBRID_CHANCE:
			winning_seed = candidate
			break
	check(winning_seed >= 0, "Find winning seed for all hybrid pairs")
	if winning_seed < 0:
		return
	for hybrid in defs.HYBRID_IDS:
		var parents: Array = defs.get_plant(hybrid)["parents"]
		for reverse in [false, true]:
			GameState.new_game()
			var first: String = parents[1] if reverse else parents[0]
			var second: String = parents[0] if reverse else parents[1]
			GameState.plots[0] = {"plant_id": first, "stage": 2, "ticks": 0}
			GameState.plots[3] = {"plant_id": second, "stage": 2, "ticks": 0}
			GameState.rng.seed = winning_seed
			GameState.harvest(0)
			check(GameState.unlocked_hybrids == [hybrid], "Vertical neighbors discover " + hybrid)
			check(GameState.fragments == defs.reward_of(first), "Parent harvest reward preserved")
			check(GameState.plant(0, hybrid), "Discovered hybrid can be planted: " + hybrid)
			GameState.plots[0] = {"plant_id": first, "stage": 2, "ticks": 0}
			var rng_before := GameState.rng.state
			check(GameState.try_hybrid(0) == "", "Already discovered hybrid cannot repeat")
			check(GameState.rng.state == rng_before, "No eligible hybrid consumes no RNG")
			var snapshot: Dictionary = JSON.parse_string(JSON.stringify(GameState.to_dict()))
			GameState.new_game()
			GameState.from_dict(snapshot)
			check(GameState.unlocked_hybrids == [hybrid], "Hybrid persists after reload: " + hybrid)
			check(GameState.rng.state == rng_before, "Hybrid replay preserves RNG")

func _test_partial_and_clamped_tuning_preview() -> void:
	GameState.new_game()
	GameState.antenna = {"frequency": 2, "amplitude": 1, "phase": 3}
	var before := JSON.stringify(GameState.to_dict())
	var partial := {"frequency": 0}
	var partial_match := GameState.tuning_match_for(
		{"frequency": 0, "amplitude": 1, "phase": 3}, partial
	)
	check(is_equal_approx(partial_match, 1.0), "Partial proposed tuning inherits untouched current antenna axes")
	check(JSON.stringify(GameState.to_dict()) == before, "Partial tuning comparison does not mutate the garden")
	check(partial == {"frequency": 0}, "Partial tuning comparison does not rewrite caller settings")

	var outside_dials := {"frequency": -8, "amplitude": 99, "phase": 3}
	var bounded_match := GameState.tuning_match_for(
		{"frequency": 0, "amplitude": 3, "phase": 3}, outside_dials
	)
	check(is_equal_approx(bounded_match, 1.0), "Proposed tuning values clamp to the physical dial range")
	check(outside_dials == {"frequency": -8, "amplitude": 99, "phase": 3},
		"Dial-bound clamping leaves the proposed settings untouched")

	var extended_target := {"frequency": 2, "amplitude": 1, "phase": 3, "legacy_axis": 99}
	var extended_match := GameState.tuning_match_for(extended_target, {})
	check(is_equal_approx(extended_match, 1.0),
		"Unknown target axes are ignored while omitted proposed axes use current antenna values")
	check(extended_target.has("legacy_axis") and extended_target["legacy_axis"] == 99,
		"Ignoring an unsupported target axis does not rewrite caller data")
	check(is_zero_approx(GameState.tuning_match_for({"legacy_axis": 1}, {})),
		"A target without physical antenna axes has no tuning match")

	var low_outlier_match := GameState.tuning_match_for({"frequency": -99}, {"frequency": 0})
	var high_outlier_match := GameState.tuning_match_for({"frequency": 99}, {"frequency": 3})
	check(is_equal_approx(low_outlier_match, 1.0) and is_equal_approx(high_outlier_match, 1.0),
		"Out-of-range external targets clamp to the nearest physical dial value")


func _test_signal_seed_reload_matrix() -> void:
	# Exercise every possible cycle offset and a reload at a non-zero turn.
	for seed_value in range(GameState.SIGNAL_CYCLE.size()):
		GameState.new_game()
		GameState.rng_seed = seed_value
		GameState.rng.seed = 7000 + seed_value
		GameState.tick = seed_value + 5
		var expected_current := GameState.current_signal()
		var expected_next := GameState.next_signal()
		var expected_rng_state := GameState.rng.state
		var expected_cycle: Array[Dictionary] = []
		for offset in range(GameState.SIGNAL_CYCLE.size()):
			expected_cycle.append(GameState.signal_at_tick(GameState.tick + offset))
		var unique_cycle: Array[Dictionary] = []
		for broadcast in expected_cycle:
			if not unique_cycle.has(broadcast):
				unique_cycle.append(broadcast)
		check(unique_cycle.size() == GameState.SIGNAL_CYCLE.size(),
			"Seed %d retains twelve distinct broadcasts from an offset turn" % seed_value)
		var saved := GameState.to_dict()
		GameState.rng_seed = 999 + seed_value
		GameState.tick = 0
		GameState.from_dict(saved)
		check(GameState.current_signal() == expected_current,
			"Seed %d current broadcast survives reload" % seed_value)
		check(GameState.next_signal() == expected_next,
			"Seed %d next broadcast survives reload" % seed_value)
		check(GameState.rng.state == expected_rng_state,
			"Seed %d forecast and reload preserve gameplay RNG" % seed_value)
		for offset in range(GameState.SIGNAL_CYCLE.size()):
			check(GameState.signal_at_tick(GameState.tick + offset) == expected_cycle[offset],
				"Seed %d broadcast offset %d replays after reload" % [seed_value, offset])


func _test_research_backup_recovery() -> void:
	# A newer primary save must not erase research present in the validated backup.
	SaveManager.reset_game()
	GameState.unlock_research("first_lock")
	check(SaveManager.save_now(), "Persist first observatory transmission")
	GameState.unlock_research("first_harvest")
	check(SaveManager.save_now(), "Persist later observatory transmission")
	check(SaveManager._write(SaveManager.SAVE_PATH, "{interrupted"),
		"Simulate interrupted primary archive save")
	check(SaveManager.load_game(), "Recover observatory archive from backup")
	check(GameState.research_unlocked == ["first_lock"],
		"Backup restores the exact previously committed research milestones")
	check(not GameState.research_unlocked.has("first_harvest"),
		"Recovery does not invent the uncommitted later milestone")

	var research := preload("res://data/Research.gd")
	var journal = preload("res://scenes/Journal.tscn").instantiate()
	add_child(journal)
	var unlocked_visible := false
	var locked_hint_visible := false
	var locked_message_hidden := true
	for child in journal.get_node("Root/Scroll/List").get_children():
		if not child is Label:
			continue
		if child.text.contains(research.RECORDS["first_lock"].message):
			unlocked_visible = true
		if child.text == "Transmission locked\n" + research.RECORDS["first_harvest"].hint:
			locked_hint_visible = true
		if child.text.contains(research.RECORDS["first_harvest"].message):
			locked_message_hidden = false
	check(unlocked_visible, "Recovered research reveals its original observatory log")
	check(locked_hint_visible, "Unrecovered research keeps its discovery hint")
	check(locked_message_hidden, "Locked observatory log remains hidden after recovery")
	journal.queue_free()


func _test_mixed_garden_tuning_strategies() -> void:
	# Two endpoint strategies should favor different members of a mixed six-plot garden.
	var garden := ["moss", "fern", "lily", "orchid", "mist", "moonflower"]
	var low_dials := {"frequency": 0, "amplitude": 0, "phase": 0}
	var high_dials := {"frequency": 3, "amplitude": 3, "phase": 3}
	var low_wins := 0
	var high_wins := 0
	var low_total := 0.0
	var high_total := 0.0
	for pid in garden:
		GameState.antenna = low_dials.duplicate()
		var low_chance := GameState.growth_chance_for(pid, 0.5)
		GameState.antenna = high_dials.duplicate()
		var high_chance := GameState.growth_chance_for(pid, 0.5)
		low_total += low_chance
		high_total += high_chance
		if low_chance > high_chance:
			low_wins += 1
		elif high_chance > low_chance:
			high_wins += 1
		check(low_chance >= 0.35 and low_chance <= 0.85, "Low strategy keeps growth bounded: " + pid)
		check(high_chance >= 0.35 and high_chance <= 0.85, "High strategy keeps growth bounded: " + pid)
	check(low_wins > 0 and high_wins > 0,
		"Both low and high tuning strategies benefit different plants in a mixed garden")
	check(low_total > 0.0 and high_total > 0.0,
		"Both mixed-garden strategies retain a viable growth baseline")
	check(not is_equal_approx(low_total, high_total),
		"Mixed-garden strategy choice changes the aggregate expected growth")

	# Every species must receive a measurable affinity benefit at its own preferred tuning.
	for pid in PLANT_DEFS.ALL_IDS + PLANT_DEFS.HYBRID_IDS:
		var preferred: Dictionary = PLANT_DEFS.preferred_signal(pid)
		GameState.antenna = preferred.duplicate()
		var preferred_chance := GameState.growth_chance_for(pid, 0.5)
		var distant := {}
		for axis in preferred:
			distant[axis] = 3 if int(preferred[axis]) <= 1 else 0
		GameState.antenna = distant
		var distant_chance := GameState.growth_chance_for(pid, 0.5)
		check(preferred_chance > distant_chance,
			"Preferred tuning improves growth over distant tuning: " + pid)


func _test_failed_growth_does_not_unlock_research() -> void:
	# A perfectly tuned attempt that loses its growth roll must not award research.
	GameState.new_game()
	GameState.rng_seed = 0
	GameState.tick = 0
	GameState.antenna = PLANT_DEFS.preferred_signal("moss").duplicate()
	check(GameState.current_signal() == GameState.antenna,
		"Research failure case starts with the exact broadcast and species tuning")
	check(GameState.plant(0, "moss"), "Plant moss for failed research attempt")

	var chance := GameState.current_growth_chance("moss")
	var probe := RandomNumberGenerator.new()
	var losing_seed := -1
	for candidate in range(1000):
		probe.seed = candidate
		if probe.randf() > chance:
			losing_seed = candidate
			break
	check(losing_seed >= 0, "Find deterministic failed roll under perfect tuning")
	if losing_seed < 0:
		return

	GameState.rng.seed = losing_seed
	GameState.advance_tick()
	check(GameState.plots[0]["ticks"] == 0,
		"Failed perfectly tuned growth leaves the plant unchanged")
	check(not GameState.research_unlocked.has("first_lock"),
		"Failed growth does not unlock the first perfect-transmission milestone")
	check(not GameState.research_unlocked.has("species_resonance"),
		"Failed growth does not unlock the species-affinity milestone")


func _test_full_collection_research_persistence() -> void:
	var defs := preload("res://data/plants.gd")
	var research := preload("res://data/Research.gd")
	var probe := RandomNumberGenerator.new()
	var winning_seed := -1
	for candidate in range(1000):
		probe.seed = candidate
		if probe.randf() < GameState.HYBRID_CHANCE:
			winning_seed = candidate
			break
	check(winning_seed >= 0, "Find deterministic successful hybrid discovery roll")
	if winning_seed < 0:
		return

	SaveManager.reset_game()
	for hybrid in defs.HYBRID_IDS:
		var parents: Array = defs.get_plant(hybrid)["parents"]
		for parent in parents:
			GameState.unlock_plant(parent)
		GameState.plots.clear()
		for _plot_index in range(GameState.PLOT_COUNT):
			GameState.plots.append({"plant_id": "", "stage": 0, "ticks": 0})
		GameState.plots[0] = {"plant_id": parents[0], "stage": 2, "ticks": 0}
		GameState.plots[3] = {"plant_id": parents[1], "stage": 2, "ticks": 0}
		GameState.rng.seed = winning_seed
		GameState.harvest(0)
		check(GameState.unlocked_hybrids.has(hybrid),
			"Real parent harvest discovers and records " + hybrid)

	check(GameState.unlocked_hybrids.size() == defs.HYBRID_IDS.size(),
		"All six distinct hybrids can be collected in one campaign")
	check(GameState.research_unlocked.has("first_hybrid"),
		"First hybrid milestone unlocks during collection")
	check(GameState.research_unlocked.has("full_collection"),
		"Completing the six-hybrid collection unlocks the final archive record")
	check(GameState.research_unlocked.count("full_collection") == 1,
		"Final collection milestone is recorded only once")
	check(SaveManager.save_now(), "Persist the completed hybrid collection and research archive")
	var expected_research: Array = GameState.research_unlocked.duplicate()
	GameState.new_game()
	check(SaveManager.load_game(), "Restore the completed collection from disk")
	check(GameState.unlocked_hybrids.size() == defs.HYBRID_IDS.size(),
		"All six discovered hybrids survive save and reload")
	check(GameState.research_unlocked == expected_research,
		"Every earned research milestone survives save and reload")
	check(SaveManager._read(SaveManager.SAVE_PATH).research_unlocked == expected_research,
		"Validated save stores the exact completed research archive")

	var journal = preload("res://scenes/Journal.tscn").instantiate()
	add_child(journal)
	var final_log_visible := false
	for child in journal.get_node("Root/Scroll/List").get_children():
		if child is Label and child.text.contains(research.RECORDS["full_collection"].message):
			final_log_visible = true
	check(final_log_visible, "Final observatory transmission is visible after recovery")
	journal.queue_free()
	SaveManager.reset_game()


func _format_forecast_range(values: Array[int]) -> String:
	if values.is_empty():
		return ""
	if values.min() == values.max():
		return "%d%%" % values.min()
	return "%d–%d%%" % [values.min(), values.max()]


func _test_signal_panel_forecast_display() -> void:
	GameState.new_game()
	GameState.rng_seed = 7
	GameState.rng.seed = 918273
	GameState.tick = 4
	GameState.antenna = {"frequency": 3, "amplitude": 0, "phase": 2}
	GameState.plots[0] = {"plant_id": "moss", "stage": 0, "ticks": 1}
	GameState.plots[1] = {"plant_id": "moonflower", "stage": 1, "ticks": 2}
	GameState.plots[2] = {"plant_id": "fern", "stage": 2, "ticks": 0}

	var current_signal: Dictionary = GameState.current_signal()
	var next_signal: Dictionary = GameState.next_signal()
	var current_values: Array[int] = []
	var target_values: Array[int] = []
	var keep_values: Array[int] = []
	var retune_values: Array[int] = []
	for plot in GameState.plots:
		var pid: String = str(plot["plant_id"])
		if pid.is_empty() or int(plot["stage"]) >= 2:
			continue
		current_values.append(int(round(GameState.current_growth_chance(pid) * 100.0)))
		target_values.append(int(round(GameState.preview_growth_chance(pid, current_signal) * 100.0)))
		keep_values.append(int(round(GameState.preview_growth_chance_at_tick(
			pid, GameState.antenna, GameState.tick + 1) * 100.0)))
		retune_values.append(int(round(GameState.preview_growth_chance_at_tick(
			pid, next_signal, GameState.tick + 1) * 100.0)))

	var saved_before := JSON.stringify(GameState.to_dict())
	var panel = preload("res://components/SignalPanel.tscn").instantiate()
	add_child(panel)
	panel.refresh()
	var displayed: String = panel.get_node("VBox/Growth").text
	check(displayed.contains("By plot: "), "Signal panel identifies individual growing plots")
	for index in GameState.plots.size():
		var plot: Dictionary = GameState.plots[index]
		var plant_id: String = str(plot["plant_id"])
		if plant_id == "" or int(plot["stage"]) >= 2:
			continue
		var expected_plot_chance := int(round(GameState.current_growth_chance(plant_id) * 100.0))
		var expected_signal_match := int(round(GameState.signal_match_strength() * 100.0))
		var expected_affinity_match := int(round(GameState.tuning_match(PLANT_DEFS.preferred_signal(plant_id)) * 100.0))
		var expected_keep := int(round(GameState.preview_growth_chance_at_tick(plant_id, GameState.antenna, GameState.tick + 1) * 100.0))
		var expected_retune := int(round(GameState.preview_growth_chance_at_tick(plant_id, next_signal, GameState.tick + 1) * 100.0))
		var expected_line := "P%d %s %d%% (signal %d%% · species %d%%) · next %d/%d%%" % [
			index + 1, PLANT_DEFS.display_name(plant_id), expected_plot_chance,
			expected_signal_match, expected_affinity_match, expected_keep, expected_retune
		]
		check(displayed.contains(expected_line),
			"Per-plot current and next-tick keep/retune forecasts match gameplay for plot %d" % (index + 1))
	check(not displayed.contains("P3 ") and not displayed.contains("P6 "),
		"Empty and mature plots are excluded from growth forecasts")
	check(displayed.contains("Plot growth: " + _format_forecast_range(current_values)),
		"Signal panel displays the actual current mixed-garden growth range")
	check(displayed.contains("\nAt target tuning: " + _format_forecast_range(target_values)),
		"Signal panel displays the mixed-garden target-tuning forecast")
	check(displayed.contains("\nNext tick · keep: " + _format_forecast_range(keep_values)
		+ " / retune: " + _format_forecast_range(retune_values)),
		"Signal panel distinguishes next-tick keep and retune forecasts")
	check(JSON.stringify(GameState.to_dict()) == saved_before,
		"Refreshing visible forecasts leaves all saved garden and RNG state unchanged")
	panel.queue_free()


func _test_newer_save_protection() -> void:
	var schema := preload("res://data/SaveSchema.gd")
	SaveManager.reset_game()
	GameState.fragments = 1
	check(SaveManager.save_now(), "Write the first valid save before newer-version protection")
	GameState.fragments = 2
	check(SaveManager.save_now(), "Rotate a validated save into the recovery backup")
	var future: Dictionary = SaveManager._read(SaveManager.SAVE_PATH).duplicate(true)
	future.version = schema.VERSION + 1
	var future_text := JSON.stringify(future, "  ")
	check(SaveManager._write(SaveManager.SAVE_PATH, future_text),
		"Install a simulated newer-version primary save")
	var backup_before := JSON.stringify(SaveManager._read(SaveManager.BAK_PATH))
	var game_before := JSON.stringify(GameState.to_dict())
	check(schema.future_version(future), "Future schema version is distinguished from malformed data")
	check(not schema.future_version(GameState.to_dict()), "Current schema is not treated as a future save")
	check(not schema.valid(future), "Future schema is never accepted as a current save")
	check(not SaveManager.load_game(), "Newer-version primary save is not loaded")
	check(SaveManager.writes_blocked, "Newer-version save blocks automatic writes")
	check(SaveManager.recovery_status.contains("newer version"),
		"Newer-version protection explains why progress is locked")
	check(JSON.stringify(SaveManager._read(SaveManager.SAVE_PATH)) == JSON.stringify(future),
		"Newer-version primary save remains byte-for-data unchanged")
	check(JSON.stringify(SaveManager._read(SaveManager.BAK_PATH)) == backup_before,
		"Validated recovery backup remains unchanged beside a newer save")
	check(JSON.stringify(GameState.to_dict()) == game_before,
		"Refusing a newer save leaves the in-memory garden unchanged")
	check(not SaveManager.save_now(), "Blocked newer-version save cannot be overwritten")
	SaveManager.reset_game()


func _test_unknown_species_rejected() -> void:
	GameState.new_game()
	var before := JSON.stringify(GameState.to_dict())
	check(not GameState.can_plant(0, "unknown_seed"), "Unknown species cannot be planted even when queried directly")
	GameState.unlock_plant("unknown_seed")
	check(not GameState.unlocked_plants.has("unknown_seed"), "Unknown species cannot enter the unlocked seed collection")
	check(JSON.stringify(GameState.to_dict()) == before, "Rejecting an unknown species leaves the garden and save state unchanged")
	check(not GameState.plant(0, "unknown_seed"), "Unknown species cannot bypass the catalog through planting")
	check(GameState.plots[0]["plant_id"] == "", "Rejected unknown planting leaves its plot empty")


func _test_research_archive_journal_idempotency() -> void:
	var research := preload("res://data/Research.gd")
	GameState.new_game()
	for research_id in research.IDS:
		GameState.unlock_research(research_id, false)
		GameState.unlock_research(research_id, false)
	check(GameState.research_unlocked == research.IDS,
		"Every observatory milestone is recorded once, in archive order")

	var journal = preload("res://scenes/Journal.tscn").instantiate()
	add_child(journal)
	for research_id in research.IDS:
		var record: Dictionary = research.RECORDS[research_id]
		var visible_count := 0
		for child in journal.get_node("Root/Scroll/List").get_children():
			if child is Label and child.text.contains(record.message):
				visible_count += 1
		check(visible_count == 1,
			"Unlocked observatory log appears exactly once: " + research_id)
	journal.queue_free()
