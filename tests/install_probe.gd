extends Node

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	if not is_instance_valid(CardGlobal) or get_tree().root.get_node_or_null("CardGlobal") != CardGlobal or not CardGlobal.has_layout(&"default") or not CardGlobal.has_layout(&"default_back"):
		push_error("Addon installation did not register default layouts")
		get_tree().quit(1)
		return
	var card := Card.new()
	add_child(card)
	if not card.get_layout():
		push_error("Installed addon could not create a card face")
		get_tree().quit(1)
		return
	var pile := CardPile.new()
	add_child(pile)
	card.move_to(pile, -1, CardMoveStyle.instant())
	var table := CardTable.new({&"pile": pile})
	var snapshot := table.get_snapshot()
	pile.clear_and_free()
	if not table.apply_snapshot(snapshot) or pile.is_empty() or pile.peek_top().card_id != card.card_id:
		push_error("Installed addon failed to restore a table without examples.")
		get_tree().quit(1)
		return
	var mesh_3d := CardMesh3D.new()
	add_child(mesh_3d)
	await CardGlobal.get_atlas_baker().batch_baked
	if not mesh_3d.is_baked() or mesh_3d.get_child_count(true) != 0:
		push_error("Installed addon failed to bake CardMesh3D without examples.")
		get_tree().quit(1)
		return
	mesh_3d.queue_free()
	pile.queue_free()
	await get_tree().process_frame
	print("Installation fixture passed.")
	get_tree().quit()
