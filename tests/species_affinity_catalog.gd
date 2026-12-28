extends Node

const PLANT_DEFS := preload("res://data/plants.gd")

var failures: int = 0

func _ready() -> void:
	_test_complete_affinity_catalog()
	if failures > 0:
		call_deferred("_fail_suite")

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _test_complete_affinity_catalog() -> void:
	GameState.new_game()
	var original_antenna: Dictionary = GameState.antenna.duplicate()
	var ids: Array = PLANT_DEFS.ALL_IDS + PLANT_DEFS.HYBRID_IDS
	var signatures: Array[String] = []

	for plant_id in ids:
		var preferred: Dictionary = PLANT_DEFS.preferred_signal(plant_id)
		_check(preferred.size() == 3,
			"%s must define frequency, amplitude and phase affinity" % plant_id)
		var valid_axes := true
		for axis in ["frequency", "amplitude", "phase"]:
			if not preferred.has(axis) or not (preferred[axis] is int) or int(preferred[axis]) < 0 or int(preferred[axis]) > GameState.ANTENNA_MAX:
				valid_axes = false
		_check(valid_axes, "%s affinity must use all three supported dial values" % plant_id)

		var signature := "%d:%d:%d" % [
			int(preferred.get("frequency", -1)),
			int(preferred.get("amplitude", -1)),
			int(preferred.get("phase", -1))
		]
		_check(not signatures.has(signature),
			"%s must have a distinct affinity from every other species" % plant_id)
		signatures.append(signature)

		GameState.antenna = preferred.duplicate()
		var preferred_chance := GameState.growth_chance_for(plant_id, 1.0)
		_check(is_equal_approx(preferred_chance, 0.85),
			"%s should reach the 85%% ceiling with its affinity and a perfect broadcast" % plant_id)

		var opposite := {}
		for axis in ["frequency", "amplitude", "phase"]:
			opposite[axis] = GameState.ANTENNA_MAX - int(preferred.get(axis, 0))
		GameState.antenna = opposite
		var distant_chance := GameState.growth_chance_for(plant_id, 1.0)
		_check(distant_chance < preferred_chance,
			"%s should benefit from tuning toward its own affinity" % plant_id)

		if PLANT_DEFS.HYBRID_IDS.has(plant_id):
			var parents: Array = PLANT_DEFS.get_plant(plant_id).get("parents", [])
			_check(parents.size() == 2 and PLANT_DEFS.hybrid_of(str(parents[0]), str(parents[1])) == plant_id,
				"%s must retain a valid two-parent breeding recipe" % plant_id)

	GameState.antenna = original_antenna
	_check(signatures.size() == ids.size(),
		"Every base species and hybrid must contribute one affinity signature")

func _fail_suite() -> void:
	push_error("Species affinity catalog regression suite failed: %d assertion(s)" % failures)
	get_tree().quit(1)
