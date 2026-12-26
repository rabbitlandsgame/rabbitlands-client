extends SceneTree
const Hud := preload("res://src/ui/campaign_hud.gd")
var checks := 0
var failures := 0
var guide: Control
var hud: Control
var windows: Control
var app: Node
var output := ""

func _init() -> void: run.call_deferred()
func expect(ok: bool, message: String) -> void:
	checks += 1
	if ok: print("PASS: ",message)
	else:
		failures += 1
		push_error(message)
func settle() -> void:
	for frame: int in range(4): await process_frame
func show_state(state: Dictionary, map := "greenlight") -> void:
	hud.apply_state(state,Vector2i(450,308),map,false,false)
	guide.apply_campaign(state)
	await settle()
func landing_at_the_gate() -> void:
	app.current_map = "landfall"
	app.local_actor_id = 9
	app.actors[9] = {"name":"Traveller", "kind":1, "x":61, "y":254}
	app.actors[22] = {"name":"Gate Warden Ilyon", "kind":2, "x":62, "y":255}
	app.rumour_link = {"enabled":true, "marked":0}
	app.skill_training = {"mode":"open"}
	app.state_changed.emit(&"rumour_link")
	var available := {"version":1, "active":false, "available":true, "party":{"role":"eligible"}}
	guide.apply_campaign(available)
	windows.toggle_quest_journal()
	await settle()
	expect(windows.quest_count.text == "0 ACTIVE" and not guide.has_campaign()
		and windows._quest_entries.is_empty(), "The gate is offering an expedition, not reporting one in progress")
	expect(windows._draw_rumour.text == "Ask Ilyon" and windows._invitation_action.text == "Train a skill"
		and windows.quest_detail.get_parsed_text().contains("Odo"), "Show the contact and a choice after the Watchpost")
	var requests := []
	windows.landing_requested.connect(func(id: int) -> void: requests.append(id))
	windows._draw_rumour.pressed.emit()
	expect(requests == [22], "Ask the current contact without accepting a quest")
	app.map_markers[536] = {"map_id":"landfall", "actor_id":44}
	app.state_changed.emit(&"map_markers")
	await settle()
	expect(windows._invitation_action.text == "View map" and windows._draw_rumour.text == "Ask Ilyon"
		and windows.quest_detail.get_parsed_text().contains("Nash - Training"), "Keep the selected trip alongside the offer")
	app.map_markers.clear()
	app.state_changed.emit(&"map_markers")
	guide.apply_campaign(available.merged({"party":{"can_join":true}}, true))
	await settle()
	expect(guide.has_campaign() and campaign_row() == 0, "A party invitation keeps its controls")
	guide.apply_campaign(available.merged({"started":true, "run_id":"existing"}, true))
	await settle()
	expect(guide.has_campaign() and campaign_row() == 0, "An existing run keeps its place")
	guide.apply_campaign({})
	windows.quest_panel.hide()
	app.rumour_link.clear()
	app.skill_training.clear()
	app.actors.clear()
	app.local_actor_id = -1
	app.state_changed.emit(&"rumour_link")
	await settle()

func campaign_row() -> int:
	for index: int in windows._quest_entries.size():
		if bool(windows._quest_entries[index].get("_campaign",false)): return index
	return -1
func select_row(index: int) -> void:
	windows.quest_list.select(index)
	windows.quest_list.item_selected.emit(index)
func sample() -> Dictionary:
	return {"version":1,"active":true,"started":true,"available":false,"run_id":"opening-a","map":"greenlight","title":"The Ferry That Arrived Twice","key":"assess","hint":"Inspect the landing before choosing how to rescue the worker.","scene":{"id":"measure.landing.arrival","token":"arrival"},"targets":[{"id":"assess","object_id":61001,"label":"Inspect the landing","tile":[450,310],"enabled":true,"completed":false}],"party":{},"adoption":{}}
func capture(name: String) -> void:
	if output.is_empty() or DisplayServer.get_name()=="headless": return
	await RenderingServer.frame_post_draw
	expect(root.get_texture().get_image().save_png(output.path_join(name+".png"))==OK,"captured "+name)

func run() -> void:
	create_timer(90).timeout.connect(func()->void:push_error("The campaign quest UI probe timed out");quit(1))
	root.size=Vector2i(1280,720)
	output=OS.get_environment("RL_CAMPAIGN_QUEST_UI_OUT")
	if not output.is_empty():DirAccess.make_dir_recursive_absolute(output)
	app=root.get_node("AppState");app.authenticated=true
	var network:=root.get_node("Network");var recorder:=GDScript.new()
	recorder.source_code='extends "res://src/network/network_client.gd"\nvar sent_frames:Array=[]\nfunc send_frame(frame:PackedByteArray,_sensitive:=false)->Error:\n\tsent_frames.append(frame)\n\treturn OK\n'
	expect(recorder.reload()==OK,"the offline transport recorder compiles")
	network.set_script(recorder);network.call("block_for_hud_preview")
	var owner:=Control.new();root.add_child(owner)
	guide=(load("res://src/ui/lantern_guide.gd") as GDScript).new();root.add_child(guide);guide.configure(owner);guide.set_process(false)
	hud=Hud.new();root.add_child(hud);guide.attach_campaign(hud)
	windows=(load("res://src/ui/extension_windows.gd") as GDScript).new();root.add_child(windows);windows.configure(null,guide)
	await landing_at_the_gate()
	app.quest_journal.clear();app.quest_journal.append({"title":"Ordinary work","objective":"Find the lost bundle.","location":"Four Gates","current":0,"target":1,"ready":false})
	app.state_changed.emit(&"quest_journal")
	var state:=sample();state.active=false;state.started=false;state.available=true;state.erase("run_id")
	await show_state(state)
	expect(campaign_row()>=0 and not guide.is_campaign_tracked() and not guide.visible,"an available contact gets a journal entry without opening a second field window")
	state=sample();await show_state(state)
	expect(guide.is_campaign_tracked() and guide.using_campaign() and guide.card.is_visible_in_tree(),"a newly accepted active expedition uses the existing quest card automatically")
	expect(hud is Control and guide.card.is_ancestor_of(hud) and hud._panel.get_parent()==hud,"all interactive controls live inside the existing guide card, with no campaign CanvasLayer")
	expect(guide.card.objective.is_visible_in_tree() and guide.card.objective.text.contains("Inspect the landing") and not hud.is_visible_in_tree(),"the slim card retains the current objective while keeping full instructions closed")
	state.map="maps/nymara/greenlight.elm";await show_state(state)
	expect(guide.campaign_entry().location=="Greenlight","journal locations display the world name instead of internal compatibility paths")
	expect(app.quest_journal.size()==1 and not app.quest_journal[0].has("_campaign"),"the current-expedition row does not alter the server's journal")
	expect(windows._quest_entries.size()==2,"a campaign with no exact row is represented once beside ordinary quests")
	select_row(campaign_row());expect(windows.quest_track_button.text=="Untrack","the existing journal recognizes the automatically tracked campaign")
	guide.hide_button.pressed.emit();await settle()
	expect(not guide.visible and guide.using_campaign() and guide.is_campaign_tracked()
		and windows.quest_track_button.text=="Untrack" and windows.quest_show_button.visible,
		"Hide closes the expedition card while preserving its tracking and work guidance")
	state.hint="Follow the crew to the next inspection.";await show_state(state)
	expect(not guide.visible,"an objective update does not reopen a hidden expedition card")
	windows.quest_show_button.pressed.emit();await settle()
	expect(guide.visible and guide.instruction.text.contains("next inspection") and not windows.quest_show_button.visible,
		"Show quest restores the latest expedition instructions without changing tracking")
	guide.collapse.pressed.emit();await settle()
	expect(guide.compact and not hud.visible and guide.card.heading.text.contains("next inspection"),"the collapse control retains the next action in a compact ribbon")
	state.hint="Check the cargo seal.";state.scene.token="evidence";state.key="seal";state.title="One Cargo Two Claims"
	await show_state(state)
	expect(guide.compact and guide.is_campaign_tracked() and not hud.visible,"progress and a new scene preserve the minimized choice for the same run")
	expect(bool(windows._quest_entries[windows.quest_list.get_selected_items()[0]].get("_campaign",false)),"progress retains the selected expedition row when its title changes")
	guide.collapse.pressed.emit();guide.untrack.pressed.emit();await settle()
	expect(not guide.is_campaign_tracked() and not guide.card.visible and windows.quest_track_button.text=="Track","the same Untrack button hides the campaign and updates the journal")
	await show_state(state)
	expect(not guide.visible,"restating the campaign never reopens an explicitly untracked card")
	select_row(campaign_row());windows.quest_track_button.pressed.emit();await settle()
	expect(guide.visible and guide.heading.text=="One Cargo Two Claims" and not hud.visible and guide.card.objective.text=="Check the cargo seal.","Track restores the latest shared work in the slim card")
	var frames:Array=network.get("sent_frames")
	expect(frames.is_empty(),"campaign tracking and minimizing never send a dispatch tracking or gameplay command")
	state.map="twinbrook";state.phase="brook";state.scene.token="brook-arrival";await show_state(state,"twinbrook")
	expect(guide.is_campaign_tracked(),"a normal phase/map transition retains run-stable tracking")
	state.travel={"map":"landfall","npc":"Ammet Sorrel","route":"Follow the public roads."};await show_state(state,"greenlight")
	expect(not hud._scroll.visible and hud._targets.get_child_count()>0,"travel hides physical interaction controls while retaining their saved state")
	state.erase("travel");await show_state(state,"greenlight")
	expect(not hud.presentation_available() and not guide.card.visible,"a foreign-map state cannot expose campaign use or movement controls")
	state=sample();state.kind="bank";state.run_id="grove-a";state.title="The Brook's Other Bank";state.scene={};state.targets[0].label="Inspect the remaining tree care"
	app.quest_journal.clear();app.state_changed.emit(&"quest_journal");await show_state(state)
	expect(windows._quest_entries.size()==1 and campaign_row()==0,"optional work stays accessible when there is no main journal row")
	state.adoption={"state":"pending","run_id":"grove-a","revision":3,"can_adopt":false,"summary":"Record the earlier route only if you agree.","reason":"Complete your own observation first."};await show_state(state)
	select_row(0)
	expect(windows.quest_detail.text.contains("earlier route") and windows.quest_detail.text.contains("own observation"),"a learner's earlier personal account stays distinct from the current shared work")
	app.quest_archive.clear();app.quest_archive.append({"title":"An old account","location":"Coast","detail":"Recorded earlier."});windows._on_quest_view(true)
	expect(windows.quest_list.item_count==1 and not windows.quest_replay_button.visible,"a dynamic expedition entry is never fabricated into the completed archive")
	windows._on_quest_view(false)
	var replayed:=[0];hud.replay_requested.connect(func()->void:replayed[0]+=1)
	hud.set_replay_available(false);windows.sync_campaign_replay()
	expect(windows.quest_replay_button.visible and windows.quest_replay_button.disabled,"journal replay is visible but unavailable before the scene is ready")
	hud.set_replay_available(true);windows.sync_campaign_replay();windows.quest_replay_button.pressed.emit()
	expect(replayed[0]==1,"the existing quest journal requests a local replay without a tracking prerequisite")
	expect(frames.is_empty(),"a replay button sends no network acknowledgment or reward request")
	guide.apply_state({"active":true,"tutorial":"signed_ashore","title":"Speak to Nash","hint":"Meet the guide."})
	guide.set_campaign_tracked(false);await settle()
	expect(guide.visible and guide.quest_title()=="Signed Ashore","untracking an expedition restores the existing tutorial preference")
	guide.set_campaign_tracked(true)
	app.quest_journal.clear();app.quest_journal.append({"title":"Signed Ashore","objective":"Speak to Nash","location":"Greenlight","current":0,"target":1,"ready":false});app.state_changed.emit(&"quest_journal")
	select_row(0);expect(windows.quest_track_button.text=="Track","the journal offers to select the standard guide behind an expedition")
	windows.quest_track_button.pressed.emit();await show_state(state)
	expect(guide.quest_title()=="Signed Ashore" and guide.visible and guide.is_quest_tracked() and not guide.using_campaign(),"the real journal Track button restores a still-tracked standard guide without toggling it off")
	expect(frames.is_empty(),"switching to an already tracked standard guide does not issue a redundant dispatch command")
	select_row(campaign_row());expect(windows.quest_track_button.text=="Track","the background expedition offers Track when the standard guide owns the card")
	windows.quest_track_button.pressed.emit();await settle()
	expect(guide.using_campaign() and guide.card.visible and windows.quest_track_button.text=="Untrack","the real journal button restores the saved expedition in one click")
	guide.set_campaign_tracked(true);state.run_id="grove-b";await show_state(state)
	expect(guide.is_campaign_tracked(),"a separately accepted active run opens once with its own tracking choice")
	guide.set_campaign_tracked(false);state.run_id="grove-a";await show_state(state)
	expect(guide.is_campaign_tracked(),"returning to the prior run restores that run's independent choice")
	app.quest_journal.append({"title":"Another ordinary quest","objective":"Gather three supplies","location":"Four Gates","current":1,"target":3,"ready":false});app.state_changed.emit(&"quest_journal")
	select_row(1);windows.quest_track_button.pressed.emit();guide.set_campaign_tracked(true);await settle()
	expect(windows._tracked_quest_title=="Another ordinary quest" and not windows.tracked_quest.visible,"the expedition temporarily yields the one guide surface without deleting an ordinary pinned note")
	select_row(1)
	expect(windows.quest_track_button.text=="Track" and not windows.quest_list.get_item_text(1).begins_with("▶"),
		"an ordinary pin behind an expedition offers Track instead of discarding the saved choice")
	windows.quest_track_button.pressed.emit()
	await settle()
	expect(not guide.using_campaign() and windows.tracked_quest.visible and windows.quest_track_button.text=="Untrack",
		"one click restores the saved story and immediately refreshes both cards")
	guide.set_campaign_tracked(true)
	windows.quest_list.item_activated.emit(1)
	windows.quest_list.item_activated.emit(1)
	await settle()
	expect(windows.tracked_quest.visible and windows._tracked_quest_title=="Another ordinary quest" and not guide.using_campaign(),
		"repeated keyboard activation restores the same story and keeps it pinned")
	guide.set_campaign_tracked(true)
	var public_complete:=state.duplicate(true);public_complete.active=false;public_complete.started=true;public_complete.available=false;public_complete.travel={};public_complete.party={"can_join":false,"can_start_own":false}
	await show_state(public_complete)
	expect(not guide.has_campaign() and campaign_row()==-1 and guide.quest_title()=="Signed Ashore","a fully quiescent public completion removes the expedition row and restores the standard guide")
	expect(windows.tracked_quest.visible and windows.tracked_quest.get("heading").text == "Another ordinary quest" \
		and windows.tracked_quest_text.text.contains("Gather three supplies"),"the ordinary pinned quest returns after the expedition becomes quiescent")
	public_complete.travel={"map":"landfall","npc":"Ammet Sorrel","route":"Return for optional field work."};await show_state(public_complete)
	expect(guide.has_campaign() and campaign_row()>=0,"unfinished optional travel retains its real expedition entry")
	await show_state(state)
	expect(guide.has_campaign(),"an active private ending remains available for local replay even after main rewards")
	var rescue_complete := sample();rescue_complete.kind="rescue";rescue_complete.completed=false
	rescue_complete.title="The Missing Family";rescue_complete.hint="Speak with the woman."
	await show_state(rescue_complete)
	guide.hide_button.pressed.emit();await settle()
	expect(not guide.visible and guide.is_campaign_tracked(),"an active rescue can be hidden while it remains tracked")
	rescue_complete.completed=true
	guide.compact=true
	await show_state(rescue_complete)
	expect(not guide.has_campaign() and not guide.is_campaign_tracked() and campaign_row()==-1,
		"personal rescue completion removes the active journal row and tracked objective while still in the private map")
	expect(guide.card.visible and guide.heading.text=="Quest complete!" and hud.visible
		and hud._leave.visible and not hud._scroll.visible and not hud._rescue_rewards.visible,
		"completed rescue shows a simple quest-complete notice without stale conversation or reward targets")
	expect(hud._leave.text=="Continue" and not hud._replay.visible and not hud._reduced.visible
		and guide.instruction.text.contains("check in on Liora later"),"the ending offers the Liora follow-up message and one Continue action")
	expect(not guide.collapse.visible and not guide.untrack.visible and not guide.instruction.text.contains("Speak"),
		"the completion notice offers no active quest tracking or repeated conversation")
	expect(not guide.hide_button.visible and not guide.card.details_close.is_visible_in_tree(),
		"the completed rescue keeps Continue accessible without an Instructions close action")
	await capture("rescue-complete-return-1280x720")
	var departures:Array[String]=[]
	hud.action_requested.connect(func(action:String)->void:departures.append(action))
	var continue_position:Vector2=hud._leave.get_global_rect().get_center()
	var pointer:=InputEventMouseMotion.new();pointer.position=continue_position
	root.push_input(pointer,true)
	for pressed:bool in [true,false]:
		var click:=InputEventMouseButton.new();click.button_index=MOUSE_BUTTON_LEFT
		click.position=continue_position;click.pressed=pressed;root.push_input(click,true)
	await settle()
	expect(not guide.card.visible and not hud.visible,"Continue immediately dismisses the completion notice before the server responds")
	hud._leave.pressed.emit()
	expect(departures==["leave"],"Continue requests the ordinary private-map departure once")
	await show_state(rescue_complete)
	expect(not guide.card.visible and not hud.visible,"delayed completed snapshots cannot reopen the dismissed notice")
	var returned := rescue_complete.duplicate(true);returned.active=false
	await show_state(returned)
	expect(not guide.has_campaign() and guide.quest_title()=="Signed Ashore",
		"returning from a completed rescue restores the ordinary quest guide")
	app.quest_journal.append({"quest_id":1065,"title":"Check in with Liora","objective":"Visit Liora in Landfall later and ask how she is feeling.","location":"Landfall","current":0,"target":1,"ready":false})
	app.state_changed.emit(&"quest_journal");await settle()
	var followup_row:=-1
	for i:int in windows._quest_entries.size():
		if windows._quest_entries[i].title=="Check in with Liora":followup_row=i
	expect(followup_row>=0 and not windows._quest_entries[followup_row].get("_campaign",false),"Liora's follow-up is an ordinary saved journal quest")
	select_row(followup_row);windows.quest_track_button.pressed.emit();await settle()
	expect(windows.quest_track_button.text=="Untrack" and windows._tracked_quest_title=="Check in with Liora","the follow-up uses normal quest tracking")
	windows.quest_track_button.pressed.emit();await settle()
	expect(windows.quest_track_button.text=="Track" and windows._tracked_quest_title.is_empty(),"the follow-up can be untracked normally")
	rescue_complete.completed=false;rescue_complete.run_id="another-rescue"
	await show_state(rescue_complete)
	expect(guide.has_campaign() and guide.is_campaign_tracked() and guide.untrack.visible,
		"helping a new rescue retains its own active guidance after a completed personal account")
	guide.compact=false
	app.quest_journal.clear();app.quest_journal.append({"title":"The Ferry That Arrived Twice","objective":"Original server objective","location":"Greenlight","current":0,"target":3,"ready":false});app.state_changed.emit(&"quest_journal")
	state=sample();await show_state(state)
	expect(windows._quest_entries.size()==1 and campaign_row()==0,"an exact opening title reuses its existing journal row")
	guide.set_campaign_tracked(true);hud.set_replay_available(true)
	await capture("campaign-existing-quest-card-1280x720")
	windows.toggle_quest_journal();select_row(campaign_row());windows.sync_campaign_replay();await settle();await capture("campaign-existing-journal-replay-1280x720")
	windows.quest_panel.hide();root.size=Vector2i(720,480);root.content_scale_factor=1.5
	await show_state(state);guide._process(0);await settle();guide.card.open_more();await settle()
	expect(guide.card.replay_button.is_visible_in_tree() and root.get_visible_rect().encloses(guide.card.replay_button.get_global_rect()),"replay remains reachable in More in a small 150-percent window")
	expect(root.get_visible_rect().encloses(guide.card.get_global_rect()),"the shared quest card fits the small scaled viewport")
	await capture("campaign-existing-quest-card-720x480-150-percent")
	guide.apply_campaign({});await settle()
	expect(not guide.has_campaign() and not windows._quest_entries[0].get("_campaign",false),"clearing the expedition removes only its local journal presentation")
	for node:Node in [guide,windows,owner]:node.queue_free()
	await process_frame;await process_frame
	print("campaign quest UI: ",checks," checks; ",failures," failures")
	quit(1 if failures else 0)
