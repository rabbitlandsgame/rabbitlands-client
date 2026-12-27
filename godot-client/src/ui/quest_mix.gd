extends RefCounted
## A shortcut describes the *visible* recipe. Rebuild on release so a
## changed source, stack, queue, lesson or amount can't submit the old batch.
const TUTORIALS := ["watchpost", "signed_ashore", "field_dispatch"]

static func action(ui: Control, guide: Dictionary) -> Dictionary:
	if not guide.get("active", false) or guide.get("paused", false) or guide.has("waypoint") \
			or guide.get("control") != "manufacture" or guide.get("tutorial") not in TUTORIALS:
		return {}
	if not ui.manufacturing_panel.is_visible_in_tree() or not ui._training_recipe_open \
			or ui.selected_manufacturing_recipe < 0 or ui.mixing_workspace.is_editing():
		return {}
	var index: int = ui.selected_manufacturing_recipe
	var definition: Dictionary = ui.manufacturing_catalog.recipe(index)
	if definition.is_empty() or definition.output != guide.get("item") or definition.skill != guide.get("recipe_skill"):
		return {}
	var left := int(guide.get("required", 1)) - int(guide.get("count", 0))
	if left <= 0 or not definition.get("equipmentIngredients", []).is_empty():
		return {}
	var stored: bool = ui._manufacturing_from_storage()
	var source := "storage" if stored else "your pack"
	var batch: int = ui._manufacturing_quantity_value()
	var base := {"kind":"recipe", "step":guide.get("key"), "recipe":index, "quantity":batch,
		"left":left, "storage":stored, "command":"", "label":"", "tip":""}
	if not ui._mix_pending.is_empty() or AppState.mix_state.get("running", false) or ui.manufacturing_queue_running:
		base.objective = "Mixing in progress. Wait for the batch to finish."
		return base
	if batch != left:
		base.objective = "The order needs %d more. Your batch is set to %d." % [left, batch]
		base.command = "quantity"
		base.label = "Set to %d" % left
		base.tip = "Change the batch size without starting it."
		return base
	var reasons: Array = ui._manufacturing_availability(index).reasons
	var shortage: String = ui.mixing_workspace.batch_shortage(definition, batch)
	if reasons.is_empty() and not stored and not shortage.is_empty():
		reasons = [shortage]
	if not reasons.is_empty():
		base.objective = str(reasons[0]).trim_suffix(".") + "."
		if stored and shortage.is_empty() and ui.manufacturing_catalog.availability(index, AppState.inventory,
				AppState.known_knowledge, AppState.stats, AppState.inventory_names).reasons.is_empty():
			base.command = "pack"
			base.label = "Use pack"
		elif not stored and AppState.mix_state.get("near_storage", false) \
				and AppState.mix_state.get("storage_known", false) and not ui.manufacturing_source.disabled \
				and ui.manufacturing_catalog.wire_id(index) in AppState.mix_state.get("storage_recipes", []) \
				and reasons.all(func(reason: String) -> bool: return reason.begins_with("Missing ")):
			base.command = "storage"
			base.label = "Use storage"
		base.tip = "Switch ingredients only. Review the recipe before mixing."
		return base
	if ui.manufacturing_mix_one.disabled or not ui.manufacturing_mix_one.is_visible_in_tree():
		return {}
	base.command = "mix"
	base.objective = "%s is ready. Use ingredients from %s." % [definition.output, source]
	base.label = "Mix ×%d" % batch
	base.tip = "Start %d × %s using %s." % [batch, definition.output, source]
	return base

static func perform(ui: Control, shown: Dictionary) -> void:
	if AppState.trade.get("open", false) or ui._has_carry() or ui.full_map.visible \
			or ui.manufacturing_quantity.has_focus() or shown.is_empty() \
			or shown != action(ui, AppState.lantern_tutorial):
		return
	match shown.command:
		"quantity":
			ui._set_manufacturing_quantity(shown.left)
			ui._sync_manufacturing_detail()
		"pack", "storage":
			ui.manufacturing_source.button_pressed = shown.command == "storage"
		"mix":
			ui._mix_selected_now()
