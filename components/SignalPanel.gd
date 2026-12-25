extends Control

@onready var target_label: Label = $VBox/Target
@onready var next_label: Label = $VBox/Next
@onready var match_label: Label = $VBox/Match
@onready var growth_label: Label = $VBox/Growth

func refresh() -> void:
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
	for plot in GameState.plots:
		if plot["plant_id"] == "":
			empty_count += 1
		if plot["plant_id"] != "" and int(plot["stage"]) >= 2:
			mature_count += 1
		if plot["plant_id"] != "" and int(plot["stage"]) < 2:
			chances.append(int(round(GameState.current_growth_chance(plot["plant_id"]) * 100.0)))
			proposed_chances.append(int(round(GameState.preview_growth_chance(plot["plant_id"], t) * 100.0)))
			next_current_chances.append(int(round(GameState.preview_growth_chance_at_tick(plot["plant_id"], GameState.antenna, GameState.tick + 1) * 100.0)))
			next_chances.append(int(round(GameState.preview_growth_chance_at_tick(plot["plant_id"], next, GameState.tick + 1) * 100.0)))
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
	if not chances.is_empty() and mature_count > 0:
		growth_label.text += "\nReady to harvest: %d" % mature_count
	if not chances.is_empty() and empty_count > 0:
		growth_label.text += "\nEmpty plots: %d" % empty_count
	$VBox/Strength.value = strength
