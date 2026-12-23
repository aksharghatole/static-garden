extends Node

var failures: int = 0

func _ready() -> void:
	_test_all_species_across_signal_cycle()
	if failures > 0:
		call_deferred("_fail_suite")

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _test_all_species_across_signal_cycle() -> void:
	var defs := preload("res://data/plants.gd")
	GameState.new_game()
	GameState.rng_seed = 13
	GameState.rng.seed = 24681357
	GameState.tick = 5
	var saved_state := GameState.to_dict()
	var saved_json := JSON.stringify(saved_state)
	var saved_rng := GameState.rng.state
	var original_tick := GameState.tick
	var ids: Array = defs.ALL_IDS + defs.HYBRID_IDS

	for plant_id in ids:
		for offset in range(GameState.SIGNAL_CYCLE.size()):
			var target_tick := original_tick + offset
			var proposed: Dictionary = GameState.signal_at_tick(target_tick)
			var preview := GameState.preview_growth_chance_at_tick(plant_id, proposed, target_tick)

			GameState.antenna = proposed.duplicate()
			GameState.tick = target_tick
			var actual := GameState.current_growth_chance(plant_id)
			_check(is_equal_approx(preview, actual),
				"%s forecast disagrees with actual growth at signal offset %d" % [plant_id, offset])

			GameState.tick = original_tick
			GameState.antenna = saved_state.antenna.duplicate()

	GameState.from_dict(saved_state)
	_check(JSON.stringify(GameState.to_dict()) == saved_json,
		"Full ten-species forecast matrix leaves saved garden state unchanged")
	_check(GameState.rng.state == saved_rng,
		"Full ten-species forecast matrix consumes no gameplay RNG")

func _fail_suite() -> void:
	push_error("Forecast matrix regression suite failed: %d assertion(s)" % failures)
	get_tree().quit(1)
