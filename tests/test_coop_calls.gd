extends RefCounted

const Net := preload("../block_exchange/net.gd")
const Content := preload("../block_exchange/core/content.gd")
const App := preload("../block_exchange/ui/app.gd")

class Player extends Node:
	signal finished(token: int)
	var scene := ""
	var tape := {}
	var token := 0

	func play(id: int, key: String, summary: Dictionary) -> void:
		token = id
		scene = key
		tape = summary


# The transport queues the actual compressed hood.net messages. Tests can
# submit two answers before either machine has received a response.
class Endpoint extends RefCounted:
	var id: int
	var queue: Array
	var others := PackedInt32Array()
	var receive: Callable
	var page := &"bank"
	var is_open := true
	var beeps := 0
	var ringing := false
	var notices: Array[String] = []
	var net:
		get: return self
	var phone:
		get: return self
	var ui:
		get: return self

	func on(_mod, _channel, callback) -> void:
		receive = callback

	func is_host() -> bool:
		return id == 1

	func is_online() -> bool:
		return true

	func my_id() -> int:
		return id

	func peers() -> PackedInt32Array:
		return others

	func send_to(peer, _mod, _channel, data) -> bool:
		queue.append([id, peer, data])
		return true

	func send_to_host(mod, channel, data) -> bool:
		return send_to(1, mod, channel, data)

	func get_autoload(key):
		return self if key in ["Sfx", "UIManager"] else null

	func find_window(_name):
		return self

	func open(app) -> void:
		is_open = true
		show_page(app)

	func current_page() -> StringName:
		return page

	func show_page(app) -> void:
		page = StringName(app)

	func close() -> void:
		is_open = false

	func play_ui(_name, _volume) -> void:
		beeps += 1
		ringing = true

	func stop_ui(_name) -> void:
		ringing = false

	func t(message) -> String:
		return message

	func toast(message, _kind, _seconds) -> void:
		notices.append(message)


class Phone extends "../block_exchange/main.gd":
	var packets: Array[Dictionary] = []
	var plays := 0
	var aliases := {}

	func _account_for(peer: int) -> String:
		return aliases.get(peer, "player%d" % peer)

	func _new_call_player() -> Node:
		plays += 1
		return Player.new()

	func _net_apply(packet: Dictionary) -> void:
		packets.append(packet.duplicate(true))
		super(packet)

	func setup(tree, id: int, queue: Array) -> void:
		tree.root.add_child(self)
		_world = self
		hood = Endpoint.new()
		hood.id = id
		hood.queue = queue
		_exchange_net = Net.new(hood, self)
		_call_land_timer = Timer.new()
		_call_land_timer.one_shot = true
		_call_land_timer.timeout.connect(_on_call_timeout)
		add_child(_call_land_timer)
		if id == 1:
			_host_account = _account_for(1)
			_active_account = _host_account
			_base_dir = "res://block_exchange"
			_content = Content.load_dir(_base_dir.path_join("data"))
			_content.calls = [_content.calls[0]]
			_reset_market()
			_stash_account()
		else:
			market = Net.Mirror.new()

	func ring() -> void:
		calls._next_due = calls._time
		calls.tick(0.0, true, 0.0)


class Crew extends RefCounted:
	var host := Phone.new()
	var a := Phone.new()
	var b := Phone.new()
	var queue := []
	var phones := {1: host, 2: a, 3: b}

	func _init(tree, late: bool = false) -> void:
		for peer in phones:
			phones[peer].setup(tree, peer, queue)
		join(a)
		if not late: join(b)

	func join(client) -> void:
		host.hood.others.append(client.hood.id)
		client._exchange_net.request_sync()
		flush()

	func leave(client) -> void:
		host.hood.others.erase(client.hood.id)
		host._on_call_peer_left(client.hood.id)
		flush()

	func flush() -> void:
		while not queue.is_empty():
			var message: Array = queue.pop_front()
			phones[message[1]].hood.receive.call(message[0], message[2])

	func ring() -> void:
		host.ring()
		flush()

	func cleanup() -> void:
		for phone in phones.values():
			phone.hood.receive = Callable()
			phone.free()


func test_private_packets_race_client_reply_and_finish(t) -> void:
	var crew := Crew.new(t)
	var host := crew.host
	var a := crew.a
	var b := crew.b
	b.hood.is_open = false
	crew.ring()
	for client in [a, b]:
		t.check(client.packets.back() == {"type": "call_ring", "token": 1}, "ring carries only the token")
		t.check(client.hood.ringing, "each client hears the ring")
	a.call_answer(1)
	b.call_answer(1)
	crew.flush()
	t.check(host.active_call().is_empty() and b.active_call().is_empty(), "only the winner sees the story")
	t.check(host.hood.page == &"bank" and not b.hood.is_open, "restore the previous page or put the phone away")
	t.check(not host.hood.ringing and not a.hood.ringing and not b.hood.ringing, "all rings stop on answer")
	t.check(b.hood.notices == ["Someone else picked up."], "losing answer gets one friendly notice")
	var story := a.active_call()
	t.check(story.caller == "Lex Spacebar" and story.choices.size() == 2, "winner gets both choices")
	var answer: Dictionary = a.packets.back()
	t.check(answer.result.keys().size() == 6 and answer.result.ok, "answer has only metadata, id, symbol and view")
	t.check(story.keys().size() == 7 and story.has_all(["id", "token", "status", "caller", "place", "opener", "choices"]), "only story fields before choosing")
	for choice in story.choices:
		t.check(choice.keys() == ["label"], "no reply, effects, twist or shots in buttons")
	for packet in b.packets.slice(1):
		t.check(not str(packet).contains("ceo_boomerang") and not str(packet).contains("choices"), "no private view to the losing peer")
	var before: float = host.market.price("TYPE")
	a.call_choose(1, 0)
	var app := App.new()
	app._ctx = a
	app._route = "call"
	app._phone_closed()
	t.check(crew.queue.size() == 1, "closing before acknowledgement does not send a hangup")
	crew.flush()
	app._phone_closed()
	t.check(crew.queue.is_empty() and a.active_call().status == "chosen", "closing after acknowledgement preserves the choice")
	t.check(a.active_call().reply == "Nothing happened. I was at lunch. For twelve days.", "owner sees reply before scene")
	t.check(host._call_land_timer.wait_time == 20.0 and a._call_land_timer.wait_time == 3.0, "host waits 20 seconds, client shows reply for three")
	t.check(a.plays == 0 and host.plays == 0 and b.plays == 0, "no scene starts during the reply")
	a._call_land_timer.timeout.emit()
	var player: Player = a._call_player
	t.check(player.scene == "ceo_boomerang/0" and player.tape.has("twist"), "only owner plays the selected reel with its outcome")
	t.check(b.plays == 0 and host.plays == 0 and host.market.price("TYPE") == before, "host waits for owner")
	b._client_request("call_finished", [1])
	a._client_request("call_finished", [2])
	crew.flush()
	t.check(host._feed.is_empty(), "wrong sender and wrong token cannot land")
	player.finished.emit(player.token)
	var finish: Dictionary = crew.queue.front()[2]
	t.check(finish.op == "call_finished" and finish.args == [1], "completion sends only the token")
	crew.flush()
	host._exchange_net._receive(2, finish)
	crew.flush()
	t.check(host.market.price("TYPE") != before, "completion moves the price")
	for phone in [host, a, b]:
		t.check(phone._feed.size() == 1 and phone._feed[0].headline == player.tape.headline, "one shared headline even after replay")
		t.check(phone.market.price("TYPE") == host.market.price("TYPE"), "quotes match")
		t.check(phone.active_call().is_empty(), "call ended")
	t.check(host.call_result().is_empty() and b.call_result().is_empty(), "no other result page")
	t.check(a.call_result() == player.tape, "client gets the rolled result")
	for packet in b.packets:
		t.check(not packet.has("tape") and not packet.get("result", {}).has("call"), "no private packet to bystander")
	crew.cleanup()


func test_host_wins_and_clients_return_to_their_pages(t) -> void:
	var crew := Crew.new(t)
	crew.ring()
	crew.b.call_answer(1)
	crew.host.call_answer(1)
	crew.flush()
	for client in [crew.a, crew.b]:
		t.check(client.active_call().is_empty() and client.hood.page == &"bank", "host answers, both clients return")
	crew.host.call_choose(1, 0)
	t.check(crew.host.plays == 0 and crew.host.active_call().get("reply", "") != "", "the reply shows before the scene starts")
	crew.host._call_land_timer.timeout.emit()
	t.check(crew.host.plays == 1 and crew.host.calls._active.get("status") == "chosen", "the scene starts without landing the outcome")
	crew.host._call_player.finished.emit(1)
	crew.flush()
	t.check(crew.host.plays == 1 and not crew.host.call_result().is_empty(), "host keeps local playback and result")
	for client in [crew.a, crew.b]:
		t.check(client.plays == 0 and client.call_result().is_empty(), "no host scene or result on remote phones")
	crew.cleanup()


func test_hangup_membership_and_silent_client(t) -> void:
	var crew := Crew.new(t)
	crew.ring()
	crew.a.call_hangup(1)
	crew.flush()
	t.check(not crew.a.hood.ringing and crew.a.active_call().is_empty() and crew.host.hood.ringing, "client decline is local")
	crew.host.call_hangup(1)
	t.check(not crew.host.hood.ringing and crew.host.active_call().is_empty() and crew.host._feed.is_empty(), "host decline is local")
	crew.b.call_hangup(1)
	crew.flush()
	t.check(crew.host.calls._active.is_empty() and crew.host._feed.size() == 1, "all declined, one ignored outcome")
	crew.cleanup()
	crew = Crew.new(t)
	crew.b._settings.calls = false
	crew.ring()
	t.check(crew.b.hood.beeps == 0 and crew.b.hood.page == &"bank" and crew.b.active_call().is_empty(), "muted client silently declines")
	crew.cleanup()
	crew = Crew.new(t)
	crew.ring()
	crew.a.call_hangup(1)
	crew.flush()
	crew.a.call_answer(1)
	crew.flush()
	t.check(crew.a.active_call().is_empty() and crew.host.hood.ringing and crew.b.hood.ringing, "declined client cannot reclaim")
	crew.leave(crew.a)
	crew.host.call_hangup(1)
	t.check(crew.b.hood.ringing and crew.host._feed.is_empty(), "departed decline does not count against remaining players")
	crew.host.calls.tick(0.0, false, 25.0)
	crew.flush()
	t.check(crew.b.active_call().is_empty() and crew.b._feed.size() == 1, "timeout clears the last ringing phone")
	crew.cleanup()


func test_late_join_and_owner_departure(t) -> void:
	for phase in ["ringing", "choosing", "chosen"]:
		var crew := Crew.new(t, true)
		crew.ring()
		if phase != "ringing":
			crew.a.call_answer(1)
			crew.flush()
		if phase == "chosen":
			crew.a.call_choose(1, 0)
			crew.flush()
		crew.join(crew.b)
		var snapshot: Dictionary = crew.b.packets[0]
		t.check(not str(snapshot).contains("ceo_boomerang") and not str(snapshot).contains("twist"), "no call details in snapshot")
		if phase == "ringing":
			t.check(snapshot.ring == 1 and crew.b.hood.ringing, "late join starts ringing")
			crew.b.call_answer(1)
			crew.flush()
			crew.a.call_hangup(1)
			crew.flush()
			t.check(crew.b.active_call().status == "choosing", "late joiner owns the answer")
			crew.b.call_hangup(1)
			crew.flush()
		else:
			t.check(not snapshot.has("ring") and crew.b.active_call().is_empty(), "late join while busy is silent")
			crew.leave(crew.a)
		var expected: String = crew.host._content.calls[0].ignored.headline
		t.check(crew.host._feed.size() == 1 and crew.b._feed[0].headline == expected, "departure or owner hangup is ignored")
		t.check(crew.host.calls._later.is_empty(), "ignored call has no followup")
		crew.cleanup()


func test_completion_validation_and_timeout(t) -> void:
	var crew := Crew.new(t)
	crew.ring()
	for args in [[], [0], [1.0], ["1"], [1, 0]]:
		t.check(not Net.valid_request({"v": 1, "id": 1, "op": "call_finished", "args": args}), "invalid completion rejected")
	crew.host.aliases[3] = crew.host._host_account
	crew.b.call_answer(1)
	crew.flush()
	t.check(crew.host.active_call().status == "ringing", "host alias cannot answer")
	crew.host.aliases.clear()
	crew.a.call_answer(1)
	crew.flush()
	crew.a._client_request("call_finished", [1])
	crew.flush()
	t.check(crew.host._feed.is_empty(), "owner cannot finish before choosing")
	crew.a.call_choose(1, 1)
	crew.flush()
	crew.a._call_land_timer.timeout.emit()
	crew.host.calls.tick(0.0, false, 20.0)
	t.check(crew.host._feed.is_empty(), "coarse market clock cannot preempt the host timer")
	crew.host._call_land_timer.timeout.emit()
	crew.flush()
	t.check(crew.host._feed.size() == 1 and not crew.a.call_result().is_empty(), "timer fallback settles even if scene never finishes")
	t.check(crew.a._call_player == null and crew.host.call_result().is_empty(), "timeout clears client scene and leaves host alone")
	crew.a._client_request("call_finished", [1])
	crew.flush()
	t.check(crew.host._feed.size() == 1, "late finish ignored")
	crew.cleanup()


func test_remote_scene_survives_a_save_and_restores_once(t) -> void:
	var crew := Crew.new(t)
	crew.ring()
	crew.a.call_answer(1)
	crew.flush()
	crew.a.call_choose(1, 0)
	crew.flush()
	var saved: Dictionary = JSON.parse_string(JSON.stringify(crew.host.calls.to_save()))
	t.check(crew.host._feed.is_empty() and crew.host.calls._active.status == "chosen", "checkpoint leaves live scene running")
	var restored := Crew.new(t)
	restored.host.calls.from_save(saved)
	restored.flush()
	t.check(restored.host._feed.size() == 1 and restored.host._feed[0].headline == crew.a._client_tape.headline, "restore lands the original roll")
	t.check(restored.host.calls._later.size() == 1 and restored.host.calls.to_save().active.is_empty(), "next checkpoint cannot land it again")
	restored.cleanup()
	crew.cleanup()
