extends RefCounted

const Content := preload("../block_exchange/core/content.gd")
const Market := preload("../block_exchange/core/market.gd")
const Calls := preload("../block_exchange/core/calls.gd")
const Main := preload("../block_exchange/main.gd")

class FakePlayer extends RefCounted:
	signal finished

	func play() -> void:
		finished.emit()

func _setup(seed: int) -> Dictionary:
	var content := Content.load_dir("res://block_exchange/data")
	var market := Market.new()
	market.setup(content, seed)
	var calls := Calls.new()
	calls.setup(content.calls, market, market.get("_rng"))
	return {"content": content, "market": market, "calls": calls}

func _ring(seed: int) -> Dictionary:
	var state := _setup(seed)
	var calls: Calls = state.calls
	calls.tick(0.3, true, 25.0)
	return state

func test_calls_load_and_answer_view_has_clean_choices(t) -> void:
	var state := _ring(19)
	var content: Dictionary = state.content
	var calls: Calls = state.calls
	t.check(content.get("calls", []).size() == 20, "twenty calls load separately")
	t.check(not calls._active.is_empty(), "a call rings")
	var token := int(calls._active.token)
	var ringing := calls.view(token)
	t.check(ringing.get("status") == "ringing", "ring view says ringing")
	t.check(not ringing.has("caller"), "ring view hides caller")
	t.check(not ringing.has("main"), "ring view hides main outcome")
	t.check(calls.answer(token, "host").ok, "first player answers")
	var choosing := calls.view(token)
	t.check(choosing.get("caller", "") != "", "answered view has caller")
	t.check(choosing.get("opener", "") != "", "answered view has opener")
	t.check(Array(choosing.get("choices", [])).size() == 2, "answered view has two choices")
	t.check(not choosing.has("main"), "choosing view hides main outcome")
	t.check(not choosing.has("twist"), "choosing view hides twist outcome")
	t.check(not choosing.has("ignored"), "choosing view hides ignored outcome")

func test_main_active_call_exposes_page_data(t) -> void:
	var state := _ring(20)
	var calls: Calls = state.calls
	var token := int(calls._active.token)
	calls.answer(token, "host")
	var main := Main.new()
	main._host_account = "host"
	main.calls = calls
	var page := main.active_call()
	t.check(page.get("caller", "") != "", "main view has caller")
	t.check(page.get("opener", "") != "", "main view has opener")
	t.check(Array(page.get("choices", [])).size() == 2, "main view has two choice labels")
	t.check(calls.view_for("guest").is_empty(), "other accounts cannot see the answered page")
	main.free()

func test_calls_choice_waits_twenty_seconds_and_lands_once(t) -> void:
	var state := _ring(23)
	var market: Market = state.market
	var calls: Calls = state.calls
	var token := int(calls._active.token)
	t.check(calls.answer(token, "host").ok, "answer succeeds")
	var chosen := calls.choose(token, "host", 0)
	t.check(chosen.get("ok", false), "choice succeeds")
	var symbol := String(calls._active.symbol)
	var before := market.price(symbol)
	calls.tick(0.0, true, 19.0)
	t.check(not calls._active.is_empty(), "choice remains while reel plays")
	calls.tick(0.0, true, 1.0)
	var after := market.price(symbol)
	t.check(after != before, "effect lands after the deadline")
	t.check(calls._active.is_empty(), "landing clears active call")
	calls.land(token)
	t.check(calls._active.is_empty(), "second landing is ignored")

func test_calls_both_choices_roll_main_and_twist(t) -> void:
	var found := {0: {"main": false, "twist": false}, 1: {"main": false, "twist": false}}
	for seed in range(1, 300):
		for index in [0, 1]:
			var state := _ring(seed)
			var calls: Calls = state.calls
			var token := int(calls._active.token)
			calls.answer(token, "host")
			var result := calls.choose(token, "host", index)
			var outcome := String(result.get("outcome", ""))
			if found[index].has(outcome):
				found[index][outcome] = true
			if found[0].main and found[0].twist and found[1].main and found[1].twist:
				break
		if found[0].main and found[0].twist and found[1].main and found[1].twist:
			break
	t.check(found[0].main, "choice one can land main")
	t.check(found[0].twist, "choice one can land twist")
	t.check(found[1].main, "choice two can land main")
	t.check(found[1].twist, "choice two can land twist")

func test_calls_hangup_ring_choose_and_chosen(t) -> void:
	var ringing_state := _ring(31)
	var ringing: Calls = ringing_state.calls
	var ring_token := int(ringing._active.token)
	ringing.hangup(ring_token, "host")
	t.check(ringing._active.is_empty(), "hangup ends ringing call")

	var choosing_state := _ring(32)
	var choosing: Calls = choosing_state.calls
	var choosing_token := int(choosing._active.token)
	choosing.answer(choosing_token, "host")
	choosing.hangup(choosing_token, "host")
	t.check(choosing._active.is_empty(), "hangup ends choosing call")

	var chosen_state := _ring(33)
	var chosen: Calls = chosen_state.calls
	var chosen_token := int(chosen._active.token)
	chosen.answer(chosen_token, "host")
	chosen.choose(chosen_token, "host", 0)
	chosen.hangup(chosen_token, "host")
	t.check(not chosen._active.is_empty(), "hangup cannot discard a choice")
	chosen.land(chosen_token)

func test_finished_player_lands_once(t) -> void:
	var state := _ring(34)
	var calls: Calls = state.calls
	var token := int(calls._active.token)
	calls.answer(token, "host")
	calls.choose(token, "host", 0)
	var player := FakePlayer.new()
	player.finished.connect(func(): calls.land(token))
	player.play()
	t.check(calls._active.is_empty(), "finished player lands the call")
	calls.land(token)
	t.check(calls._active.is_empty(), "finished player cannot land twice")

func test_calls_save_restore_each_state_and_later(t) -> void:
	var ringing_state := _ring(41)
	var ringing_save: Dictionary = ringing_state.calls.to_save()
	var ringing_restored_state := _setup(41)
	var ringing_restored: Calls = ringing_restored_state.calls
	ringing_restored.from_save(ringing_save)
	t.check(ringing_restored._active.is_empty(), "ringing save restores without active call")

	var choosing_state := _ring(42)
	var choosing: Calls = choosing_state.calls
	var choosing_token := int(choosing._active.token)
	choosing.answer(choosing_token, "host")
	var choosing_restored_state := _setup(42)
	var choosing_restored: Calls = choosing_restored_state.calls
	choosing_restored.from_save(choosing.to_save())
	t.check(choosing_restored._active.is_empty(), "choosing save restores without active call")

	var chosen_state := _ring(43)
	var chosen: Calls = chosen_state.calls
	var chosen_token := int(chosen._active.token)
	chosen.answer(chosen_token, "host")
	chosen.choose(chosen_token, "host", 0)
	chosen.land(chosen_token)
	var after_choice_save := chosen.to_save()
	var after_choice_restored_state := _setup(43)
	var after_choice_restored: Calls = after_choice_restored_state.calls
	after_choice_restored.from_save(after_choice_save)
	t.check(after_choice_restored._active.is_empty(), "landed save restores without active call")
	t.check(after_choice_restored._heard.size() > 0, "landed save retains heard call")
	t.check(chosen._later.size() == 1, "answered call schedules later outcome")
	var later_save := chosen.to_save()
	var later_restored_state := _setup(43)
	var later_restored: Calls = later_restored_state.calls
	later_restored.from_save(later_save)
	var before_later := later_restored._later.size()
	later_restored.tick(1.1, false, 0.0)
	t.check(before_later == 1, "later save retains pending outcome")
	t.check(later_restored._later.is_empty(), "later outcome fires after restore")

func test_calls_skip_dead_and_halted_targets(t) -> void:
	var dead_state := _ring(51)
	var dead_market: Market = dead_state.market
	var dead_calls: Calls = dead_state.calls
	var dead_symbol := String(dead_calls._active.symbol)
	var dead_id := String(dead_calls._active.id)
	dead_market.asset(dead_symbol).dead = true
	dead_calls._active.clear()
	dead_calls._heard.clear()
	dead_calls._time = 0.0
	dead_calls._next_due = 0.0
	dead_calls.tick(0.3, true, 0.0)
	t.check(dead_calls._active.is_empty() or String(dead_calls._active.symbol) != dead_symbol, "dead target is skipped")
	var single_content: Dictionary = dead_state.content.duplicate(true)
	var dead_row: Dictionary = {}
	for row: Dictionary in dead_state.content.calls:
		if String(row.get("id", "")) == dead_id:
			dead_row = row
			break
	single_content.calls = [dead_row]
	var single_calls := Calls.new()
	single_calls.setup(single_content.calls, dead_market, dead_market.get("_rng"))
	single_calls._next_due = 0.0
	single_calls.tick(0.3, true, 0.0)
	t.check(single_calls._active.is_empty(), "single dead target cannot ring")

	var halted_state := _ring(52)
	var halted_market: Market = halted_state.market
	var halted_calls: Calls = halted_state.calls
	var halted_symbol := String(halted_calls._active.symbol)
	halted_market.asset(halted_symbol).halted = true
	halted_calls._active.clear()
	halted_calls._heard.clear()
	halted_calls._time = 0.0
	halted_calls._next_due = 0.0
	halted_calls.tick(0.3, true, 0.0)
	t.check(halted_calls._active.is_empty() or String(halted_calls._active.symbol) != halted_symbol, "halted target is skipped")

func test_calls_reject_malformed_requests_and_timeout(t) -> void:
	var state := _ring(61)
	var calls: Calls = state.calls
	var token := int(calls._active.token)
	t.check(not calls.answer(token, "").ok, "empty owner rejected")
	t.check(not calls.answer(token + 999, "host").ok, "unknown token rejected")
	t.check(calls.answer(token, "host").ok, "valid answer succeeds")
	t.check(not calls.choose(token, "guest", 0).ok, "wrong owner rejected")
	t.check(not calls.choose(token, "host", 99).ok, "bad choice rejected")
	calls.tick(0.0, true, 25.0)
	t.check(not calls._active.is_empty(), "answered call survives the ring timeout")
	calls.tick(0.0, true, 20.0)
	t.check(calls._active.is_empty(), "answered timeout ignores")

func test_unanswered_and_answered_timeouts(t) -> void:
	var unanswered_state := _ring(62)
	var unanswered: Calls = unanswered_state.calls
	var unanswered_token := int(unanswered._active.token)
	unanswered.tick(0.0, true, 25.0)
	t.check(unanswered._active.is_empty(), "unanswered call times out at twenty five seconds")

	var answered_state := _ring(63)
	var answered: Calls = answered_state.calls
	var answered_token := int(answered._active.token)
	answered.answer(answered_token, "host")
	answered.tick(0.0, true, 44.0)
	t.check(not answered._active.is_empty(), "answered call survives forty four seconds")
	answered.tick(0.0, true, 1.0)
	t.check(answered._active.is_empty(), "answered call times out at forty five seconds")


class FakeCallCtx extends RefCounted:
	signal ticked
	signal news_posted(item: Dictionary)
	var status := "ringing"
	var hangups := 0

	func active_call() -> Dictionary:
		return {"token": 1, "status": status}

	func call_hangup(_token: int) -> void:
		hangups += 1


func test_opening_the_phone_never_hangs_up_but_putting_it_away_does(t) -> void:
	var app = load("res://block_exchange/ui/app.gd").new()
	var ctx := FakeCallCtx.new()
	app._ctx = ctx
	app._route = "home"
	app.on_close()
	app._route = "call"
	app.on_close()
	t.check(ctx.hangups == 0, "leaving the page while the phone opens keeps the call")
	app._phone_closed()
	t.check(ctx.hangups == 1, "putting the phone away while it rings hangs up")
	ctx.status = "choosing"
	app._phone_closed()
	t.check(ctx.hangups == 2, "putting it away before choosing hangs up")
	ctx.status = "chosen"
	app._phone_closed()
	t.check(ctx.hangups == 2, "putting it away after choosing keeps the outcome")


class RingQuest extends Node:
	var can_pop := true

	func ringing_call() -> StringName:
		return &""

	func _phone_can_pop() -> bool:
		return can_pop


class RingWindows extends Node:
	var cinematic := false

	func has_blocking_window() -> bool:
		return true

	func find_window(_id: StringName):
		return null


class RingHood extends Node:
	var quest := RingQuest.new()
	var windows := RingWindows.new()

	func get_autoload(id: String) -> Node:
		return quest if id == "QuestLog" else (windows if id == "UIManager" else null)


class RingMain extends "res://block_exchange/main.gd":
	func can_play() -> bool:
		return true

	func _is_client() -> bool:
		return false


func test_an_open_phone_still_takes_calls(t) -> void:
	var main := RingMain.new()
	var fake := RingHood.new()
	main.hood = fake
	t.check(main._calls_may_ring(), "the phone being open does not silence it")
	fake.quest.can_pop = false
	t.check(not main._calls_may_ring(), "another blocking window does")
	fake.quest.free()
	fake.windows.free()
	fake.free()
	main.free()
