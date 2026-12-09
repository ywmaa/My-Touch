extends Control
class_name InspectorBase

var current_object : Resource

signal current_object_changed
@export var properties_box : PropertiesBox 
# Called when the node enters the scene tree for the first time.
func _ready():
	properties_box.connect("value_changed", value_changed)
	current_object_changed.connect(create_ui)


var _built_keys : Array = [] # The properties the UI was built for
## True while the fields are being set from the object (see update), edits are ignored then.
var _refreshing : bool = false

## The properties to show: [groups, {key: group}]. Subclasses can change it (e.g. only the
## properties shared by several selected layers).
func _get_view():
	return current_object.get_inspector_properties()

func create_ui():
	_built_keys = _property_keys()
	#print("(" + get_script().resource_path.get_file() + ") UI Refresh")
	properties_box.clear()
	
	if !current_object:
		return
	if !_get_view():
		return
	var PropertiesView : Array = _get_view()
	var PropertiesGroups : Array[String] = PropertiesView[0]
	var PropertiesToShow : Dictionary = PropertiesView[1]
	
	for group in PropertiesGroups:
		properties_box.add_group(group)
		for property in PropertiesToShow:
			if PropertiesToShow[property] == group:
				
				if property.contains(","): # An Enum
					var property_info : PackedStringArray = property.split(",")
					var property_key : String = property_info[0]
					property_info.remove_at(0)
					if property_key.ends_with(":dropdown"): # "name:dropdown,A,B,C": a drop-down list, not buttons
						property_key = property_key.trim_suffix(":dropdown")
						properties_box.add_dropdown(property_key, property_info, current_object.get(property_key))
						continue
					properties_box.add_options(property_key, property_info, current_object.get(property_key))
					continue
				
				if property.ends_with(":choices"): # "name:choices": text with a list to pick from (get_property_choices)
					var choices_key : String = property.trim_suffix(":choices")
					var choices : Array = current_object.get_property_choices(choices_key) if current_object.has_method("get_property_choices") else []
					properties_box.add_string_choices(choices_key, str(current_object.get(choices_key)), choices, current_object.get_empty_choice_label(choices_key) if current_object.has_method("get_empty_choice_label") else "")
					continue
				# a string but actually an image path property
				var property_value = current_object.get(property.split(":")[0] if property.contains(":") else property)
				if property.contains("image_path"):
					properties_box.add_image_edit(property, property_value)
					continue
				if property_value is Callable:
					properties_box.add_button(property, property_value)
					continue
				if property_value is int:
					if property.contains(":"): # hardness_property:min:1.0:max:100.0
						var property_info : PackedStringArray = property.split(":")
						var property_key = property_info[0]
						property_info.remove_at(0)
						var minvalue : float = -99999900000.0
						var maxvalue : float = 99999900000.0
						for i in property_info.size()-1:
							if property_info[i] == "minvalue":
								minvalue = float(property_info[i+1])
							if property_info[i] == "maxvalue":
								maxvalue = float(property_info[i+1])
						
						properties_box.add_int(property_key, property_value, minvalue, maxvalue)
					else:
						properties_box.add_int(property, property_value)
					continue
				if property_value is float:
					if property.contains(":"): # hardness_property:min:1.0:max:100.0
						var property_info : PackedStringArray = property.split(":")
						var property_key = property_info[0]
						property_info.remove_at(0)
						var minvalue : float = 0.0
						var maxvalue : float = 100.0
						var step : float = 0.1
						for i in property_info.size()-1:
							if property_info[i] == "minvalue":
								minvalue = float(property_info[i+1])
							if property_info[i] == "maxvalue":
								maxvalue = float(property_info[i+1])
							if property_info[i] == "step":
								step = float(property_info[i+1])
						
						properties_box.add_float(property_key, property_value, minvalue, maxvalue, step)
					else:
						properties_box.add_float(property, property_value)
					continue
				if property_value is String:
					properties_box.add_string(property, property_value)
					continue
				if property_value is bool:
					properties_box.add_bool(property, property_value)
					continue
				if property_value is Vector2:
					if property.contains(":"): # vector_property:lock_aspect(bool)
						var property_info : PackedStringArray = property.split(":")
						var property_key = property_info[0]
						property_info.remove_at(0)
						var lock_aspect_key : String = property_info[0]
						var lock_aspect : bool = current_object.get(lock_aspect_key)
						properties_box.add_vector2(property_key, property_value, lock_aspect_key, lock_aspect)
					else:
						properties_box.add_vector2(property, property_value)
					continue
				if property_value is Color:
					properties_box.add_color(property, property_value)
					continue
				if property_value is Dictionary and property_value.has("rgb"): # Curves (LayerCurves)
					properties_box.add_curves(property, property_value)
					continue
				if property_value is Gradient:
					properties_box.add_gradient(property, property_value)
					continue
				if property_value is base_resource:
					properties_box.add_resource(property, property_value)
					continue
		properties_box.end_group()
	
## Property keys of the current object (they change when e.g. a brush preset is added).
func _property_keys() -> Array:
	if !current_object or !current_object.has_method("get_inspector_properties"):
		return []
	var view = _get_view()
	return view[1].keys() if view is Array and view.size() > 1 else []

func update():
	if _property_keys() != _built_keys: # Different settings now: rebuild instead of updating
		create_ui()
		return
	_refreshing = true # The fields fire "changed" when set: not the user editing
	for k in properties_box._keys:
		properties_box._keys[k] = current_object.get(k)
	properties_box.update()
	_refreshing = false

func value_changed(property:String, value):
	current_object.disconnect("changed",update)
	current_object.set(property, value)
	current_object.connect("changed",update)
	if !_get_view():
		return
	var PropertiesView : Array = _get_view()
	var PropertiesToShow : Dictionary = PropertiesView[1]
	if PropertiesToShow.size() != properties_box._editors.size():
		current_object_changed.emit()
