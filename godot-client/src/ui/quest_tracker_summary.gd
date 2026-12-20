extends RefCounted
## Presentation only. Counters and recovery identities come from current quest
## state; these summaries never issue actions or alter authoritative progress.
const FieldReadout := preload("res://src/ui/campaign_field_readout.gd")
const AllyRecovery := preload("res://src/ui/campaign_ally_recovery.gd")

static func _empty(full: String) -> Dictionary:
	return {"objective":"", "ribbon_objective":"", "counter":"", "ribbon_counter":"", "progress":-1.0, "urgent":false,
		"alert":"", "recovery":{}, "secondary":"", "cargo":"", "full_objective":full}

static func _number(value: int) -> String:
	var digits := str(maxi(0,value))
	var grouped := ""
	while digits.length() > 3:
		grouped = "," + digits.right(3) + grouped
		digits = digits.left(digits.length()-3)
	return digits + grouped

static func _short_goal(value: int) -> String:
	# Abbreviate exact whole units only; never round an unfinished receipt.
	for scale: int in [1000000,1000]:
		if value >= scale and value % scale == 0:
			return _number(roundi(float(value)/float(scale))) + ("m" if scale == 1000000 else "k")
	return _number(value)

static func _counter(result: Dictionary, label: String, current: int, target: int) -> void:
	if target <= 1: return
	result.counter = "%s · %s / %s" % [label,_number(current),_number(target)]
	result.ribbon_counter = "%s / %s" % [_number(current),_short_goal(target)]
	result.progress = clampf(float(maxi(0,current))/float(target),0.0,1.0)

static func _unfinished(ledger: Dictionary, skip: Array = []) -> Dictionary:
	for row: Dictionary in ledger.get("objectives",[]):
		if str(row.get("id","")) in skip or str(row.get("label","")).begins_with("Optional:"): continue
		if int(row.get("current",0)) < int(row.get("target",0)): return row
	return {}

static func _named_objective(ledger: Dictionary, identity: String) -> Dictionary:
	for row: Dictionary in ledger.get("objectives",[]):
		if str(row.get("id","")) == identity: return row
	return {}

static func _task(result: Dictionary, row: Dictionary) -> void:
	if row.is_empty(): return
	result.objective = str(row.get("label",""))
	result.counter = ""; result.ribbon_counter = ""; result.progress = -1.0
	_counter(result,"Progress",int(row.get("current",0)),int(row.get("target",0)))

static func _preferred(snapshot: Dictionary) -> String:
	for identity: String in snapshot.get("preferred_targets",[]):
		for target: Dictionary in snapshot.get("targets",[]):
			if str(target.get("id","")) != identity or identity in ["storage","return","leave"] \
					or not bool(target.get("enabled",true)) or bool(target.get("completed",false)) \
					or str(target.get("label","")).begins_with("Optional"): continue
			return str(target.get("label",""))
	# Finish is a real next step once this player's required work is complete.
	for target: Dictionary in snapshot.get("targets",[]):
		if str(target.get("id","")) == "finish" and bool(target.get("enabled",false)):
			return str(target.get("label",""))
	return ""

static func _crew(result: Dictionary, workers: Array) -> void:
	if workers.is_empty(): return
	var standing := workers.filter(func(worker: Dictionary) -> bool:
		return not bool(worker.get("downed",false)) and int(worker.get("health",1)) > 0).size()
	result.secondary = "Crew %d / %d" % [standing,workers.size()]

static func _cargo(result: Dictionary, ledger: Dictionary, resource: String) -> void:
	# Native bags are in transit, not secured progress. Unknown or empty cargo
	# needs no extra card row, and must never be inferred from a shipment goal.
	var carried: Variant = ledger.get("carried")
	if typeof(carried) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(carried)) \
			or float(carried) != floor(float(carried)) or float(carried) <= 0: return
	result.cargo = "In workers' bags · %s %s" % [_number(int(carried)),resource]

static func _field_action(readout: Dictionary, fallback: String) -> String:
	# The shared readout places progress first and the actual current action
	# last. Keep that complete authored instruction, including needed materials.
	if bool(readout.get("urgent",false)): return fallback
	var lines := str(readout.get("text","")).split("\n",false)
	return str(lines[-1]) if not lines.is_empty() else fallback

static func _water_final_loads(ledger: Dictionary, water: Dictionary) -> bool:
	# Native cut includes secured stock, loading bins and bags. It can exceed
	# a shortened legacy goal, so compare to production objectives when present.
	var cut: Dictionary = water.get("cut",{})
	var unfinished := false
	for identity: String in ["kelp","cress"]:
		var goal := FieldReadout.objective_target(ledger,identity,int((water.get("goals",{}) as Dictionary).get(identity,0)))
		if goal <= 0 or not cut.has(identity) or int(cut[identity]) < goal: return false
		unfinished = unfinished or int((water.get("stored",{}) as Dictionary).get(identity,0)) < goal
	return unfinished

static func _supply(result: Dictionary, snapshot: Dictionary, readout: Dictionary, local: bool) -> void:
	var ledger: Dictionary = snapshot.get("shelves",{})
	var fire: Dictionary = ledger.get("fire",{})
	var water: Dictionary = ledger.get("water",{})
	var growers: Dictionary = ledger.get("growers",{})
	if not fire.is_empty():
		_crew(result,fire.get("workers",[]))
		if str(fire.get("step","")) == "extract":
			if str(fire.get("stage","")) in ["fire","fire_coal"]:
				var goal := int(fire.get("recovered_goal",0))+int(fire.get("mined_goal",0))
				var secured := int(fire.get("recovered",0))+int(fire.get("mined",0))
				var final_bags := goal > 0 and secured < goal and secured+int(fire.get("carried",0)) >= goal
				result.objective = "Guard the final " + ("Coal" if str(fire.get("stage","")) == "fire_coal" else "Flint") \
					+ " delivery" if final_bags else "Protect miners and hauling paths"
				var resource := "Coal" if str(fire.get("stage","")) == "fire_coal" else "Flint"
				result.ribbon_objective = "Guard final " + resource + " load" if final_bags else "Guard " + resource + " crew"
				if local: _cargo(result,fire,resource)
			else: result.objective = _field_action(readout,"Protect the crew and loading paths")
			_counter(result,"Coal secured" if str(fire.get("stage","")) == "fire_coal" else "Flint secured",
				int(fire.get("recovered",0))+int(fire.get("mined",0)),
				int(fire.get("recovered_goal",0))+int(fire.get("mined_goal",0)))
		else:
			var preparation := _unfinished(ledger,["secured"])
			if not preparation.is_empty(): _task(result,preparation)
		return
	if not water.is_empty():
		_crew(result,water.get("workers",[]))
		result.objective = _field_action(readout,str(result.objective))
		if str(water.get("stage","")) == "water_cutters":
			match str(water.get("command","wait")):
				"wait":
					result.objective = "Order Work at the crew station"
					result.ribbon_objective = "Order Work"
				"regroup":
					result.objective = "Meet crew; then order Work"
					result.ribbon_objective = "Meet the crew"
				"work":
					var final_loads := _water_final_loads(ledger,water)
					result.objective = "Guard the final delivery route" if final_loads else "Protect cutters and Ada's route"
					result.ribbon_objective = "Guard final delivery" if final_loads else "Guard cutters"
			for identity: String in ["kelp","cress"]:
				var goal := FieldReadout.objective_target(ledger,identity,int((water.get("goals",{}) as Dictionary).get(identity,0)))
				var stored := int((water.get("stored",{}) as Dictionary).get(identity,0))
				if goal <= 0 or stored >= goal: continue
				var resource := "Kelp" if identity == "kelp" else "Watercress"
				_counter(result,resource + " secured",stored,goal)
				if local and str(water.get("command","wait")) == "work":
					var cargo := FieldReadout.water_cargo(water,identity)
					if not cargo.is_empty() and int(cargo.bags)+int(cargo.loading) > 0:
						result.cargo = "%s · Bags %s · Loading %s" % [resource,_number(int(cargo.bags)),_number(int(cargo.loading))]
				break
		elif str(water.get("stage","")) == "water_barge":
			var landings := _named_objective(ledger,"landings")
			_counter(result,"Landings reached",int(water.get("landing",0)),int(landings.get("target",0)))
			var hull: Variant = water.get("hull")
			if local and typeof(hull) in [TYPE_INT,TYPE_FLOAT] and is_finite(float(hull)) \
					and float(hull) == floor(float(hull)) and float(hull) >= 0 and float(hull) <= 100:
				result.secondary = "Hull %d / 100" % int(hull)
		return
	if not growers.is_empty() and not bool(growers.get("raid",false)):
		_crew(result,growers.get("workers",[]))
		var identity := str(growers.get("field","sage"))
		var crop := "Sage" if identity == "sage" else "Hearthroot"
		result.objective = "Protect the " + crop + " harvesters"
		result.ribbon_objective = "Guard " + crop + " crew"
		var row := _named_objective(ledger,identity)
		_counter(result,crop + " secured",int((growers.get("stored",{}) as Dictionary).get(identity,0)),int(row.get("target",0)))
		if local: _cargo(result,growers,crop)

## An island posting can pay out at its own muster. The server decides
## which desk or worksite is available, including after an encounter.
static func report_tip(contract: Dictionary, leaving := false) -> String:
	var step: Dictionary = contract.get("next_step", {})
	var detail := str(step.get("detail", "")).strip_edges()
	if not detail.is_empty():
		return detail
	return ("Leave the encounter to report. Your next step will show where to collect your pay."
		if leaving else "Report your completed assignment here to collect your pay.")

static func campaign(snapshot: Dictionary, current_map := "") -> Dictionary:
	var result := _empty(FieldReadout.instructions(snapshot))
	if str(snapshot.get("kind","")) == "contracts":
		var contract := EloriaProtocol.ContractsProtocol.current(snapshot)
		var step: Dictionary = contract.get("next_step",{})
		var objective_id := str(step.get("objective_id",""))
		if not str(step.get("action","")).is_empty():
			result.objective = str(step.action)
			_counter(result,"Progress",int(step.current),int(step.target))
		else:
			result.objective = str(snapshot.get("hint",contract.get("description","Follow the contract instructions.")))
			for objective: Dictionary in contract.get("objectives",[]):
				if int(objective.current) < int(objective.target):
					_task(result,objective); objective_id = str(objective.id); break
			if not (snapshot.get("travel",{}) as Dictionary).is_empty(): result.objective = FieldReadout.instructions(snapshot)
			if str(contract.get("status","")) == "ready":
				result.objective = "Report here" if contract.get("eligible", false) else "Report to Batu Ensh"
		result.ribbon_objective = str(contract.get("title",snapshot.get("title","Landfall contract")))
		var workers: Array = ((snapshot.get("contracts",{}) as Dictionary).get("encounter",{}) as Dictionary).get("workers",[])
		_crew(result,workers)
		for objective: Dictionary in contract.get("objectives",[]):
			if str(objective.id) == "sites" and objective_id != "sites" and int(objective.current) < int(objective.target):
				result.secondary = "Samples %s / %s" % [_number(int(objective.current)),_number(int(objective.target))]
		var patients := AllyRecovery.patients(snapshot,current_map if not current_map.is_empty() else str(snapshot.get("map","")))
		if not patients.is_empty():
			result.recovery = patients[0]
			if not bool(patients[0].get("wounded",false)):
				result.urgent = true
				result.alert = str(patients[0].name) + " is down — use Heal Target."
		return result
	var travel: Dictionary = snapshot.get("travel",{})
	if not travel.is_empty():
		var npc := str(travel.get("npc",""))
		result.objective = "Speak with " + npc if not npc.is_empty() and (str(snapshot.get("kind","")) != "rescue" \
			or str(snapshot.get("key","")) == "rescue_checkin") else "Go to " + str(travel.label) if travel.has("label") else result.full_objective
		return result
	if bool(snapshot.get("completed",false)):
		result.objective = "Quest complete"
		return result
	if bool((snapshot.get("party",{}) as Dictionary).get("waiting_for_scene",false)):
		result.objective = "Wait for the party's conversation"
		return result
	var adoption: Dictionary = snapshot.get("adoption",{})
	if str(adoption.get("state","")) == "pending":
		result.objective = str(adoption.get("summary","Review the shared quest outcome"))
		return result
	var ledger: Dictionary = snapshot.get("shelves",{})
	var phase := str(ledger.get("phase",snapshot.get("stage","")))
	var local := current_map.is_empty() or EloriaProtocol.map_id_from_reference(current_map) \
		== EloriaProtocol.map_id_from_reference(str(snapshot.get("map","")))
	var readout := FieldReadout.summary(snapshot) if local else {}
	result.objective = result.full_objective
	if phase == "work":
		_task(result,_unfinished(ledger))
		if str(result.objective).is_empty(): result.objective = _preferred(snapshot)
		if str(snapshot.get("kind","")) == "shelves": _supply(result,snapshot,readout,local and bool(snapshot.get("active",false)))
		var preferred := _preferred(snapshot)
		if not preferred.is_empty() and _unfinished(ledger).is_empty(): result.objective = preferred
	elif str(snapshot.get("kind","")) == "shelves" and phase == "report":
		result.objective = "Speak with Ilka Tarn" if bool(snapshot.get("available",false)) else "Return to Ilka at The True Note"
	if bool(readout.get("urgent",false)):
		result.urgent = true
		result.alert = str(readout.get("text","")).split("\n",false)[0]
	var patients := AllyRecovery.patients(snapshot,str(snapshot.get("map","")) if current_map.is_empty() else current_map)
	if not patients.is_empty():
		result.recovery = patients[0]
		if str(snapshot.get("kind","")) == "rescue": result.ribbon_objective = "Heal " + str(patients[0].name)
	return result

static func guide(payload: Dictionary) -> Dictionary:
	var full := str(payload.get("hint",""))
	var result := _empty(full)
	result.objective = full if not full.is_empty() else str(payload.get("title","Follow your current objective"))
	var challenge := str(payload.get("challenge", ""))
	if not challenge.is_empty():
		result.challenge = challenge
		result.full_objective = full + "\n" + challenge
	var item := str(payload.get("item",""))
	_counter(result,item if not item.is_empty() else "Progress",int(payload.get("count",0)),int(payload.get("required",0)))
	return result

static func _ledger_row(result: Dictionary, label: String, value: String) -> void:
	result.ledger.append({"label":label,"value":value})

static func _stored_quantity(current: int, goal: int, resource: String) -> String:
	return _number(current) + (" / " + _number(goal) if goal > 0 else "") + " " + resource

static func _typed_cargo(values: Dictionary) -> String:
	var parts: PackedStringArray = []
	for pair: Array in [["kelp","Kelp"],["cress","Watercress"]]:
		if values.has(pair[0]) and int(values[pair[0]]) > 0:
			parts.append(_number(int(values[pair[0]])) + " " + str(pair[1]))
	return " · ".join(parts) if not parts.is_empty() else "0"

static func instructions(snapshot: Dictionary, current_map := "") -> Dictionary:
	var result := {"text":FieldReadout.instructions(snapshot),"ledger":[],"note":"","guidance":"",
		"replaces_supply_ledger":false}
	if str(snapshot.get("kind","")) == "contracts":
		var contract := EloriaProtocol.ContractsProtocol.current(snapshot)
		for objective: Dictionary in contract.get("objectives",[]):
			_ledger_row(result,str(objective.label),"%s / %s" % [_number(int(objective.current)),_number(int(objective.target))])
		var preparation: Dictionary = contract.get("preparation",{})
		for check: Dictionary in preparation.get("checks",[]):
			var detail := str(check.detail)
			_ledger_row(result,"Essentials · "+str(check.label),"Ready"+(" · "+detail if not detail.is_empty() else "") if bool(check.ready) else detail if not detail.is_empty() else "Needed")
		if not preparation.is_empty() and not bool(preparation.ready) and not str(preparation.reason).is_empty() \
				and not str(result.text).contains(str(preparation.reason)):
			result.guidance = str(preparation.reason)
		result.replaces_supply_ledger = not contract.is_empty()
		result.note = "Unfinished contract progress is kept when you pause."
		return result
	var ledger: Dictionary = snapshot.get("shelves",{})
	if str(snapshot.get("kind","")) != "shelves" or not bool(snapshot.get("active",false)) \
			or str(snapshot.get("run_id","")).is_empty() or str(ledger.get("phase","")) != "work" \
			or not (snapshot.get("travel",{}) as Dictionary).is_empty() \
			or (not current_map.is_empty() and EloriaProtocol.map_id_from_reference(current_map) \
				!= EloriaProtocol.map_id_from_reference(str(snapshot.get("map","")))):
		return result
	var workers: Array = []
	var fire: Dictionary = ledger.get("fire",{})
	var water: Dictionary = ledger.get("water",{})
	var growers: Dictionary = ledger.get("growers",{})
	if not fire.is_empty():
		workers = fire.get("workers",[])
		if str(fire.get("step","")) == "extract" and str(fire.get("stage","")) in ["fire","fire_coal"]:
			var resource := "Coal" if str(fire.stage) == "fire_coal" else "Flint"
			var quotas := true
			for pair: Array in [["recovered","Recovered secured"],["mined","Mined secured"]]:
				var key := str(pair[0])
				var valid := fire.has(key) and fire.has(key+"_goal") and int(fire[key]) >= 0 and int(fire[key+"_goal"]) > 0
				quotas = quotas and valid
				if valid: _ledger_row(result,str(pair[1]),_stored_quantity(int(fire[key]),int(fire[key+"_goal"]),resource))
			if fire.has("carried"): _ledger_row(result,"In workers' bags",_number(int(fire.carried)) + " " + resource)
			result.replaces_supply_ledger = quotas
	elif not water.is_empty():
		workers = water.get("workers",[])
		if str(water.get("stage","")) == "water_cutters":
			var stored: Dictionary = water.get("stored",{})
			var bins: Dictionary = water.get("bins",{})
			var complete_goals := true
			var bags_known := true
			var bags := {}
			for pair: Array in [["kelp","Kelp"],["cress","Watercress"]]:
				var identity := str(pair[0])
				var row := _named_objective(ledger,identity)
				var goal := FieldReadout.objective_target(ledger,identity,int((water.get("goals",{}) as Dictionary).get(identity,0)))
				var valid := stored.has(identity) and goal > 0
				# Objective targets are the actual production contract. A legacy
				# wire goal alone may have grown to preserve already cut cargo.
				complete_goals = complete_goals and valid and int(row.get("target",0)) > 0
				if valid: _ledger_row(result,str(pair[1])+" secured",_stored_quantity(int(stored[identity]),goal,"").strip_edges())
				var cargo := FieldReadout.water_cargo(water,identity)
				var known := not cargo.is_empty()
				if known:
					bags[identity] = cargo.bags
				bags_known = bags_known and known
			if bins.has("kelp") and bins.has("cress") and int(bins.kelp)+int(bins.cress) > 0:
				_ledger_row(result,"At loading point",_typed_cargo(bins))
			if bags_known: _ledger_row(result,"In workers' bags",_typed_cargo(bags))
			result.replaces_supply_ledger = complete_goals
	elif not growers.is_empty():
		workers = growers.get("workers",[])
		var identity := str(growers.get("field",""))
		if not bool(growers.get("raid",false)) and identity in ["sage","root"]:
			var crop := "Sage" if identity == "sage" else "Hearthroot"
			var stored: Dictionary = growers.get("stored",{})
			var row := _named_objective(ledger,identity)
			if stored.has(identity):
				_ledger_row(result,"Crew storage",_stored_quantity(int(stored[identity]),int(row.get("target",0)),crop))
			if growers.has("carried"): _ledger_row(result,"In workers' bags",_number(int(growers.carried)) + " " + crop)
			result.replaces_supply_ledger = stored.has(identity) and int(row.get("target",0)) > 0
	if not workers.is_empty():
		var standing := workers.filter(func(worker: Dictionary) -> bool:
			return not bool(worker.get("downed",false)) and int(worker.get("health",1)) > 0).size()
		_ledger_row(result,"Crew", "%d / %d standing" % [standing,workers.size()])
		if workers.any(func(worker: Dictionary) -> bool: return int(worker.get("actor_id",0)) > 0):
			result.note = "Use Heal Target to revive a fallen worker."
	var readout := FieldReadout.summary(snapshot)
	var guidance := _field_action(readout,"")
	if not guidance.is_empty() and guidance != str(result.text).strip_edges(): result.guidance = guidance
	return result
