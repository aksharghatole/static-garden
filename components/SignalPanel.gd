extends Control

const PLANT_DEFS := preload("res://data/plants.gd")

@onready var target_label: Label = $VBox/Target
@onready var next_label: Label = $VBox/Next
@onready var match_label: Label = $VBox/Match
@onready var growth_label: Label = $VBox/Growth

func refresh() -> void:
	growth_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var t: Dictionary = GameState.current_signal()
	var next: Dictionary = GameState.next_signal()
	var strength := int(round(GameState.signal_match_strength() * 100.0))
	target_label.text = "Target  F:%d A:%d P:%d" % [t["frequency"], t["amplitude"], t["phase"]]
	next_label.text = "Next  F:%d A:%d P:%d" % [next["frequency"], next["amplitude"], next["phase"]]
	match_label.text = "Match: %d%%" % strength
	var mature_count := 0
	var empty_count := 0
	var chances: Array[int] = []
	var proposed_chances: Array[int] = []
	var next_current_chances: Array[int] = []
	var next_chances: Array[int] = []
	var plot_forecasts: Array[String] = []
	for index in GameState.plots.size():
		var plot: Dictionary = GameState.plots[index]
		var plant_id: String = str(plot["plant_id"])
		if plant_id == "":
			empty_count += 1
			continue
		if int(plot["stage"]) >= 2:
			mature_count += 1
			continue
		var current_chance := int(round(GameState.current_growth_chance(plant_id) * 100.0))
		var next_keep_chance := int(round(GameState.preview_growth_chance_at_tick(plant_id, GameState.antenna, GameState.tick + 1) * 100.0))
		var next_retune_chance := int(round(GameState.preview_growth_chance_at_tick(plant_id, next, GameState.tick + 1) * 100.0))
		var signal_match := int(round(GameState.signal_match_strength() * 100.0))
		var affinity_match := int(round(GameState.tuning_match(PLANT_DEFS.preferred_signal(plant_id)) * 100.0))
		chances.append(current_chance)
		proposed_chances.append(int(round(GameState.preview_growth_chance(plant_id, t) * 100.0)))
		next_current_chances.append(int(round(GameState.preview_growth_chance_at_tick(plant_id, GameState.antenna, GameState.tick + 1) * 100.0)))
		next_chances.append(int(round(GameState.preview_growth_chance_at_tick(plant_id, next, GameState.tick + 1) * 100.0)))
		plot_forecasts.append("P%d %s %d%% (signal %d%% · species %d%%) · next %d/%d%%" % [
			index + 1, PLANT_DEFS.display_name(plant_id), current_chance, signal_match, affinity_match,
			next_keep_chance, next_retune_chance
		])
	if chances.is_empty():
		if mature_count > 0 and empty_count > 0:
			growth_label.text = "Harvest mature plants or plant more seeds"
		else:
			growth_label.text = "Harvest mature plants to make room" if mature_count > 0 else "Plant seeds to see growth odds"
	elif chances.min() == chances.max():
		growth_label.text = "Plot growth: %d%%" % chances.min()
	else:
		growth_label.text = "Plot growth: %d–%d%%" % [chances.min(), chances.max()]
	if not proposed_chances.is_empty():
		var forecast: String = "%d%%" % proposed_chances.min() if proposed_chances.min() == proposed_chances.max() else "%d–%d%%" % [proposed_chances.min(), proposed_chances.max()]
		growth_label.text += "\nAt target tuning: " + forecast
	if not next_chances.is_empty():
		var keep_forecast: String = "%d%%" % next_current_chances.min() if next_current_chances.min() == next_current_chances.max() else "%d–%d%%" % [next_current_chances.min(), next_current_chances.max()]
		var retune_forecast: String = "%d%%" % next_chances.min() if next_chances.min() == next_chances.max() else "%d–%d%%" % [next_chances.min(), next_chances.max()]
		growth_label.text += "\nNext tick · keep: %s / retune: %s" % [keep_forecast, retune_forecast]
	if not plot_forecasts.is_empty():
		growth_label.text += "\nBy plot: " + " · ".join(plot_forecasts)
	if not chances.is_empty() and mature_count > 0:
		growth_label.text += "\nReady to harvest: %d" % mature_count
	if not chances.is_empty() and empty_count > 0:
		growth_label.text += "\nEmpty plots: %d" % empty_count
	$VBox/Strength.value = strength
