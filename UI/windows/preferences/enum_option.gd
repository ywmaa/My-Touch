extends OptionButton

## A preference picked from a list, saved as the item's index (only append to the list).

@export var config_variable : String
@export var options : PackedStringArray

func _ready() -> void:
	if item_count == 0:
		for option in options:
			add_item(option)

func init_from_config(config : ConfigFile) -> void:
	if config.has_section_key("config", config_variable):
		select(clampi(int(config.get_value("config", config_variable)), 0, item_count - 1))

func update_config(config : ConfigFile) -> void:
	config.set_value("config", config_variable, selected)
