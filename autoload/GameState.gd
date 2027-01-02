extends Node

const PLANT_DEFS := preload("res://data/plants.gd")
const RESEARCH := preload("res://data/Research.gd")
const PLOT_COUNT := 6
const PLOT_COLUMNS := 3
const HYBRID_CHANCE := 0.25
const ANTENNA_MAX := 3
const ANTENNA_AXES := ["frequency", "amplitude", "phase"]
const TICKS_PER_STAGE := 3
# A deliberate 12-turn broadcast gives the player more than one short dial pattern to learn.
const SIGNAL_CYCLE := [
	Vector3i(0, 0, 0), Vector3i(1, 2, 3), Vector3i(2, 1, 0), Vector3i(3, 3, 2),
	Vector3i(1, 0, 2), Vector3i(0, 3, 1), Vector3i(2, 2, 3), Vector3i(3, 1, 1),
	Vector3i(0, 2, 2), Vector3i(2, 0, 1), Vector3i(3, 2, 0), Vector3i(1, 3, 3),
]

var rng_seed: int = 0
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var tick: int = 0
var fragments: int = 0
var antenna := {"frequency": 0, "amplitude": 0, "phase": 0}
var plots: Array = []
var unlocked_plants: Array = []
var unlocked_hybrids: Array = []
var log_history: Array = []
var research_unlocked: Array = []

func _ready() -> void:
	new_game()

func new_game() -> void:
	rng_seed = int(Time.get_unix_time_from_system())
	rng.seed = rng_seed
	tick = 0
	fragments = 0
	antenna = {"frequency": 0, "amplitude": 0, "phase": 0}
	plots.clear()
	for i in PLOT_COUNT:
		plots.append({"plant_id": "", "stage": 0, "ticks": 0})
	unlocked_plants = ["moss", "fern"]
	unlocked_hybrids = []
	research_unlocked = []
	log_history.clear()
	add_log("Signal acquired.")
	SignalBus.game_reset.emit()
	SignalBus.model_changed.emit()

func current_signal() -> Dictionary:
	return signal_at_tick(tick)

func next_signal() -> Dictionary:
	return signal_at_tick(tick + 1)

func signal_at_tick(signal_tick: int) -> Dictionary:
	var offset := int(posmod(rng_seed, SIGNAL_CYCLE.size()))
	var broadcast: Vector3i = SIGNAL_CYCLE[posmod(signal_tick + offset, SIGNAL_CYCLE.size())]
	return {"frequency": broadcast.x, "amplitude": broadcast.y, "phase": broadcast.z}

func current_growth_chance(plant_id: String) -> float:
	return preview_growth_chance(plant_id, antenna)

# Preview proposed settings without mutating antenna, tick or RNG state.
func preview_growth_chance(plant_id: String, proposed: Dictionary) -> float:
	return preview_growth_chance_at_tick(plant_id, proposed, tick)

func preview_growth_chance_at_tick(plant_id: String, proposed: Dictionary, signal_tick: int) -> float:
	var broadcast := tuning_match_for(signal_at_tick(signal_tick), proposed)
	var affinity := tuning_match_for(PLANT_DEFS.preferred_signal(plant_id), proposed)
	return _growth_probability(broadcast, affinity)

func growth_chance_for(plant_id: String, broadcast_match: float) -> float:
	var affinity := tuning_match(PLANT_DEFS.preferred_signal(plant_id))
	return _growth_probability(broadcast_match, affinity)

func _growth_probability(broadcast_match: float, affinity: float) -> float:
	var bounded_broadcast := clampf(broadcast_match, 0.0, 1.0)
	var bounded_affinity := clampf(affinity, 0.0, 1.0)
	return 0.35 + 0.20 * bounded_broadcast + 0.30 * bounded_affinity

func signal_match_strength() -> float:
	return tuning_match(current_signal())

func tuning_match(target: Dictionary) -> float:
	return tuning_match_for(target, antenna)

func tuning_match_for(target: Dictionary, proposed: Dictionary) -> float:
	var total := 0
	var max_total := 0
	# Only physical antenna controls contribute; ignore unknown keys in external previews.
	for axis in ANTENNA_AXES:
		if not target.has(axis):
			continue
		var current_value: int = int(antenna.get(axis, 0))
		var proposed_value: int = clampi(int(proposed.get(axis, current_value)), 0, ANTENNA_MAX)
		# Treat externally supplied targets like physical dial values too.
		var target_value: int = clampi(int(target[axis]), 0, ANTENNA_MAX)
		var diff: int = abs(proposed_value - target_value)
		max_total += ANTENNA_MAX
		total += max(0, ANTENNA_MAX - diff)
	if max_total == 0:
		return 0.0
	return float(total) / float(max_total)

func adjust_antenna(axis: String, delta: int) -> void:
	if not antenna.has(axis):
		return
	var v: int = clamp(int(antenna[axis]) + delta, 0, ANTENNA_MAX)
	if v == antenna[axis]:
		return
	antenna[axis] = v
	SignalBus.antenna_changed.emit(axis, v)
	SignalBus.model_changed.emit()

func can_plant(plot_index: int, plant_id: String) -> bool:
	if plot_index < 0 or plot_index >= plots.size():
		return false
	if not PLANT_DEFS.ALL_IDS.has(plant_id) and not PLANT_DEFS.HYBRID_IDS.has(plant_id):
		return false
	if plots[plot_index]["plant_id"] != "":
		return false
	if not unlocked_plants.has(plant_id):
		return false
	return true

func plant(plot_index: int, plant_id: String) -> bool:
	if not can_plant(plot_index, plant_id):
		return false
	plots[plot_index]["plant_id"] = plant_id
	plots[plot_index]["stage"] = 0
	plots[plot_index]["ticks"] = 0
	SignalBus.plant_planted.emit(plot_index, plant_id)
	SignalBus.model_changed.emit()
	return true

func advance_tick() -> void:
	# Resolve growth against the signal currently shown to the player.
	var broadcast_match := signal_match_strength()
	var grew := false
	tick += 1
	for i in plots.size():
		var p: Dictionary = plots[i]
		if p["plant_id"] == "":
			continue
		if p["stage"] >= 2:
			continue
		var growth_chance := growth_chance_for(p["plant_id"], broadcast_match)
		if rng.randf() > growth_chance:
			continue
		grew = true
		var plant_id: String = p["plant_id"]
		if is_equal_approx(tuning_match(PLANT_DEFS.preferred_signal(plant_id)), 1.0):
			unlock_research("species_resonance")
			if PLANT_DEFS.HYBRID_IDS.has(plant_id):
				unlock_research("hybrid_resonance")
		p["ticks"] += 1
		if p["ticks"] >= TICKS_PER_STAGE:
			p["ticks"] = 0
			p["stage"] += 1
	if grew and is_equal_approx(broadcast_match, 1.0):
		unlock_research("first_lock")
	SignalBus.tick_advanced.emit(tick)
	SignalBus.model_changed.emit()

func adjacent_plots(plot_index: int) -> Array[int]:
	var neighbors: Array[int] = []
	if plot_index < 0 or plot_index >= PLOT_COUNT:
		return neighbors
	if plot_index % PLOT_COLUMNS > 0:
		neighbors.append(plot_index - 1)
	if plot_index % PLOT_COLUMNS < PLOT_COLUMNS - 1:
		neighbors.append(plot_index + 1)
	if plot_index >= PLOT_COLUMNS:
		neighbors.append(plot_index - PLOT_COLUMNS)
	if plot_index + PLOT_COLUMNS < PLOT_COUNT:
		neighbors.append(plot_index + PLOT_COLUMNS)
	return neighbors

func try_hybrid(plot_index: int) -> String:
	if plot_index < 0 or plot_index >= plots.size():
		return ""
	var parent: Dictionary = plots[plot_index]
	if int(parent["stage"]) < 2:
		return ""
	var candidates: Array[String] = []
	for index in adjacent_plots(plot_index):
		if index >= plots.size():
			continue
		var neighbor: Dictionary = plots[index]
		if int(neighbor["stage"]) < 2:
			continue
		var hybrid := PLANT_DEFS.hybrid_of(parent["plant_id"], neighbor["plant_id"])
		if not hybrid.is_empty() and not unlocked_hybrids.has(hybrid) and not candidates.has(hybrid):
			candidates.append(hybrid)
	if candidates.is_empty() or rng.randf() >= HYBRID_CHANCE:
		return ""
	return candidates[rng.randi_range(0, candidates.size() - 1)]

func harvest(plot_index: int) -> void:
	if plot_index < 0 or plot_index >= plots.size():
		return
	var p: Dictionary = plots[plot_index]
	if p["plant_id"] == "" or p["stage"] < 2:
		return
	var hybrid := try_hybrid(plot_index)
	var def: Dictionary = PLANT_DEFS.get_plant(p["plant_id"])
	var reward: int = int(def.get("reward", 1))
	fragments += reward
	unlock_research("first_harvest")
	SignalBus.plant_harvested.emit(plot_index, p["plant_id"], reward)
	SignalBus.fragments_changed.emit(fragments)
	add_log("%s harvested. +%d fragments." % [def.get("name", p["plant_id"]), reward])
	p["plant_id"] = ""
	p["stage"] = 0
	p["ticks"] = 0
	if not hybrid.is_empty():
		unlocked_hybrids.append(hybrid)
		SignalBus.hybrid_discovered.emit(hybrid)
		if not unlocked_plants.has(hybrid):
			unlocked_plants.append(hybrid)
		update_collection_research()
		add_log("Hybrid discovered: %s! Seed unlocked. +%d fragments." % [PLANT_DEFS.display_name(hybrid), reward])
	SignalBus.model_changed.emit()

func unlock_plant(plant_id: String) -> void:
	if not PLANT_DEFS.ALL_IDS.has(plant_id) and not PLANT_DEFS.HYBRID_IDS.has(plant_id):
		return
	if not unlocked_plants.has(plant_id):
		unlocked_plants.append(plant_id)
		update_collection_research()
		SignalBus.model_changed.emit()

func try_unlock_with_fragments() -> bool:
	var cost := 5
	if fragments < cost:
		return false
	for pid in PLANT_DEFS.ALL_IDS:
		if not unlocked_plants.has(pid):
			fragments -= cost
			unlock_plant(pid)
			SignalBus.fragments_changed.emit(fragments)
			add_log("New seed unlocked: %s." % PLANT_DEFS.get_plant(pid).get("name", pid))
			return true
	return false

func unlock_research(id: String, announce: bool = true) -> void:
	if not RESEARCH.IDS.has(id) or research_unlocked.has(id):
		return
	research_unlocked.append(id)
	if announce:
		add_log("Research recovered. Read the observatory journal.")

func update_collection_research(announce: bool = true) -> void:
	var all_base := true
	for pid in PLANT_DEFS.ALL_IDS:
		if not unlocked_plants.has(pid):
			all_base = false
	if all_base:
		unlock_research("base_collection", announce)
	if not unlocked_hybrids.is_empty():
		unlock_research("first_harvest", announce)
		unlock_research("first_hybrid", announce)
	if unlocked_hybrids.size() == PLANT_DEFS.HYBRID_IDS.size():
		unlock_research("full_collection", announce)

func add_log(msg: String) -> void:
	log_history.push_front(msg)
	if log_history.size() > 20:
		log_history.resize(20)
	SignalBus.log_added.emit(msg)

func to_dict() -> Dictionary:
	return {
		"version": 2,
		"research_unlocked": research_unlocked.duplicate(),
		"rng_seed": rng_seed,
		# JSON numbers may lose 64-bit precision; preserve RNG state as text.
		"rng_state": str(rng.state),
		"tick": tick,
		"fragments": fragments,
		"antenna": antenna.duplicate(),
		"plots": plots.duplicate(true),
		"unlocked_plants": unlocked_plants.duplicate(),
		"unlocked_hybrids": unlocked_hybrids.duplicate(),
		"log_history": log_history.duplicate(),
	}

func from_dict(d: Dictionary) -> void:
	rng_seed = int(d.get("rng_seed", 0))
	rng.seed = rng_seed
	var saved_state = d.get("rng_state", "")
	if saved_state is String and saved_state.is_valid_int():
		rng.state = int(saved_state)
	tick = int(d.get("tick", 0))
	fragments = int(d.get("fragments", 0))
	var a: Dictionary = d.get("antenna", {})
	antenna = {
		"frequency": int(a.get("frequency", 0)),
		"amplitude": int(a.get("amplitude", 0)),
		"phase": int(a.get("phase", 0)),
	}
	plots = d.get("plots", [])
	while plots.size() < PLOT_COUNT:
		plots.append({"plant_id": "", "stage": 0, "ticks": 0})
	unlocked_plants = d.get("unlocked_plants", ["moss", "fern"])
	unlocked_hybrids = d.get("unlocked_hybrids", [])
	log_history = d.get("log_history", [])
	research_unlocked = d.get("research_unlocked", []).duplicate()
	# Infer only milestones supported by existing collection data in older saves.
	update_collection_research(false)
	SignalBus.game_loaded.emit()
	SignalBus.model_changed.emit()
