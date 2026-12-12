##The basic data containers for the card class.
##
##Extend this resource to fit your card needs.
##[br][br]Subclasses should add [code]@tool[/code] so the layout name enum appears in the inspector.

@abstract @tool @icon("uid://cvwcyhqx6fvdk")
class_name CardResource extends Resource

##If valid, the layout will be used instead of the default front layout.
@export var front_layout_name: StringName = ""
@export var back_layout_name: StringName = ""
## Optional key for restoring this card definition. Defaults to its saved resource path.
@export var definition_id: StringName = &""


func _validate_property(property: Dictionary) -> void:
	if property.name == "front_layout_name" or property.name == "back_layout_name":
		var options: String = ",".join(LayoutID.get_all())
		property.hint = PROPERTY_HINT_ENUM
		property.hint_string = options


## Identifies a template that may be shared by multiple live cards.
func get_definition_id() -> StringName:
	return definition_id if not definition_id.is_empty() else StringName(resource_path)


## Override to select the fields a visible card contributes to a snapshot.
func to_snapshot_data() -> Dictionary:
	var data := {}
	for key in _snapshot_properties():
		var value = get(key)
		if _is_snapshot_value(value):
			data[key] = value
	return data.duplicate(true)


## Restores the fields written by [method to_snapshot_data] on a local copy.
func apply_snapshot_data(data: Dictionary) -> void:
	var allowed := _snapshot_properties()
	for key in data:
		if allowed.has(key) and _is_snapshot_value(data[key]):
			set(key, data[key])


func _snapshot_properties() -> Dictionary:
	var result: Dictionary = {}
	for property in get_property_list():
		var name := String(property.get("name", ""))
		if name.is_empty() or name.begins_with("_"):
			continue
		if name in ["script", "resource_path", "resource_name", "resource_scene_unique_id", "resource_local_to_scene", "definition_id"]:
			continue
		var usage := int(property.get("usage", 0))
		if (usage & PROPERTY_USAGE_STORAGE) != 0:
			result[name] = true
	return result


func _is_snapshot_value(value, depth: int = 0) -> bool:
	if depth > 8:
		return false

	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_STRING_NAME:
			return true
		TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_RECT2, TYPE_RECT2I:
			return true
		TYPE_VECTOR3, TYPE_VECTOR3I, TYPE_VECTOR4, TYPE_VECTOR4I:
			return true
		TYPE_PLANE, TYPE_QUATERNION, TYPE_AABB, TYPE_BASIS, TYPE_TRANSFORM2D, TYPE_TRANSFORM3D, TYPE_PROJECTION:
			return true
		TYPE_COLOR, TYPE_NODE_PATH:
			return true
		TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY:
			return true
		TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_STRING_ARRAY:
			return true
		TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_VECTOR4_ARRAY, TYPE_PACKED_COLOR_ARRAY:
			return true
		TYPE_ARRAY:
			for item in value:
				if not _is_snapshot_value(item, depth + 1):
					return false
			return true
		TYPE_DICTIONARY:
			for key in value.keys():
				if not _is_snapshot_value(key, depth + 1):
					return false
				if not _is_snapshot_value(value[key], depth + 1):
					return false
			return true
		_:
			return false
