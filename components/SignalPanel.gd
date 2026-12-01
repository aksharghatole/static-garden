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
	growth_label.text = "Growth this tick: %d%%" % int(round(GameState.current_growth_chance() * 100.0))
	$VBox/Strength.value = strength
