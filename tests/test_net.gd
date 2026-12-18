extends RefCounted

const ExchangeNet := preload("../block_exchange/net.gd")
const Portfolio := preload("../block_exchange/core/portfolio.gd")
const Achievements := preload("../block_exchange/core/achievements.gd")

class ApiStub extends RefCounted:
	var sent: Array = []
	var host := true
	func on(_mod, _channel, _callback) -> void: pass
	func is_host() -> bool: return host
	func peers() -> PackedInt32Array: return PackedInt32Array([2])
	func my_id() -> int: return 1 if host else 2
	func send_to(peer, _mod, _channel, data) -> bool:
		sent.append({"peer": peer, "data": data})
		return true
	func send_to_host(_mod, _channel, data) -> bool:
		sent.append({"peer": 1, "data": data})
		return true

class ContextStub extends RefCounted:
	var calls := 0
	var packets: Array = []
	func can_play() -> bool: return true
	func _net_trade(_peer, _request) -> Dictionary:
		calls += 1
		return {"ok": true}
	func _net_private(peer) -> Dictionary: return {"peer": peer, "cash": 5}
	func _net_snapshot(peer) -> Dictionary: return {"type": "snapshot", "own": _net_private(peer)}
	func _net_apply(packet) -> void: packets.append(packet)

class WalletStub extends RefCounted:
	var cash := 1000
	var paid := 0
	var present := true
	func ready() -> bool: return present
	func can_pay() -> bool: return present
	func available() -> int: return cash
	func take(amount: int) -> bool:
		if amount <= 0 or amount > cash or not present: return false
		cash -= amount
		return true
	func give(amount: int, _earned: int = -1) -> void:
		paid += amount
		cash += amount

class PublisherStub extends RefCounted:
	func publish(_advance: bool = false) -> void: pass

class HoodStub extends RefCounted:
	func t(message: String) -> String: return message

class HostContext extends "../block_exchange/main.gd":
	var wallets := {1: WalletStub.new(), 2: WalletStub.new()}
	var bodies := {1: RefCounted.new(), 2: RefCounted.new()}
	var notifications: Array = []
	var forged_account := false
	func _is_client() -> bool: return false
	func can_play() -> bool: return true
	func day() -> int: return 1
	func _wallet_for(peer: int): return wallets.get(peer, WalletStub.new())
	func _player_for(peer: int): return bodies.get(peer)
	func _account_for(peer: int) -> String: return "host" if peer == 1 or forged_account else "guest"
	func _peer_for(account: String) -> int: return 1 if account == "host" else 2
	func _owner_toast(message: String, _kind: int = 0) -> void:
		notifications.append({"account": _active_account, "message": message})
	func _emit_ticked() -> void: pass


func test_wire_round_trip_and_chunk_limits(t) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 17
	var noise := PackedByteArray()
	noise.resize(70000)
	for i in noise.size(): noise[i] = rng.randi_range(0, 255)
	var packet := {"type": "snapshot", "noise": noise, "price": 0.000000000001,
		"news": [{"headline": "Unc called", "tip_id": "abc", "tip_status": "real", "from": "Unc"}]}
	var parts := ExchangeNet.encode(packet, 8)
	t.check(parts.size() > 1, "large snapshots split into safe transport chunks")
	var net := ExchangeNet.new()
	var decoded := {}
	for part in parts:
		t.check(var_to_bytes(part).size() < 65536, "every message fits hood.net's 64KB cap")
		decoded = net.decode_part(part)
	t.check(decoded.get("noise") == noise, "chunk assembly preserves bytes")
	t.check(decoded.get("price") == packet.price, "tiny prices retain exact precision")
	t.check(decoded.get("news") == packet.news, "tip metadata survives unchanged")
	t.check(net.decode_part({"v": 1, "seq": 1, "index": -1, "total": 1, "bytes": PackedByteArray()}).is_empty(), "invalid chunk indexes rejected")
	noise.resize(ExchangeNet.MAX_BYTES + 1)
	t.check(ExchangeNet.encode({"large": noise}).is_empty(), "oversized decoded snapshots rejected")


func test_requests_validate_and_replays_do_not_trade_twice(t) -> void:
	var api := ApiStub.new()
	var ctx := ContextStub.new()
	var net := ExchangeNet.new(api, ctx)
	var buy := {"v": 1, "id": 1, "op": "buy", "args": ["TEST", 100]}
	t.check(ExchangeNet.valid_request(buy), "valid purchase accepted")
	for args in [["TEST", -1], ["TEST", 1.5], ["TEST", 1000000001], ["TEST", 1, "fake price"]]:
		t.check(not ExchangeNet.valid_request({"v": 1, "id": 2, "op": "buy", "args": args}), "malformed budget rejected")
	t.check(not ExchangeNet.valid_request({"v": 1, "id": 2, "op": "sell", "args": ["TEST", NAN]}), "NaN shares rejected")
	t.check(not ExchangeNet.valid_request({"v": 1, "id": 2, "op": "sell", "args": ["TEST", INF]}), "infinite shares rejected")
	t.check(not ExchangeNet.valid_request({"v": 1, "id": 2, "op": "give_money", "args": []}), "unknown operations rejected")
	t.check(ExchangeNet.valid_request({"v": 1, "id": 2, "op": "open_lev", "args": ["TEST", 100, 10, -1]}), "leverage request supported")
	t.check(not ExchangeNet.valid_request({"v": 1, "id": 2, "op": "open_lev", "args": ["TEST", 100, 999, -1]}), "invalid leverage rejected")
	net._receive(2, buy)
	net._receive(2, buy)
	net._receive(99, {"v": 1, "id": 2, "op": "buy", "args": ["TEST", 100]})
	t.check(ctx.calls == 1, "replay and unauthenticated sender cannot move money")
	var decoder := ExchangeNet.new()
	var reply := decoder.decode_part(api.sent.back().data)
	t.check(not reply.result.ok and reply.result.request_id == 1, "duplicate receives correlated failure result")


func test_rate_limits_and_client_accepts_only_host(t) -> void:
	var net := ExchangeNet.new()
	t.check(net.allow(2, "trade", 2, 1000, 0), "first request allowed")
	t.check(net.allow(2, "trade", 2, 1000, 1), "burst under limit allowed")
	t.check(not net.allow(2, "trade", 2, 1000, 2), "excess request rejected")
	t.check(net.allow(3, "trade", 2, 1000, 2), "peers have separate request budgets")
	t.check(net.allow(2, "trade", 2, 1000, 1000), "request budget refills")
	var api := ApiStub.new()
	api.host = false
	var ctx := ContextStub.new()
	var client := ExchangeNet.new(api, ctx)
	var result := client.request("sell", ["TEST", 2.5])
	t.check(result.ok and result.pending and result.request_id == 1, "client gets correlated pending result")
	var packet := ExchangeNet.encode({"type": "private", "own": {"cash": 1}})[0]
	client._receive(3, packet)
	t.check(ctx.packets.is_empty(), "another client's forged state ignored")
	client._receive(1, packet)
	t.check(ctx.packets.size() == 1, "host state accepted")


func test_mirror_prices_histories_and_relaunch(t) -> void:
	var mirror := ExchangeNet.Mirror.new()
	mirror.apply({"type": "snapshot", "day": 1, "assets": [{"key": "COIN", "symbol": "COIN", "name": "Coin", "price": 10.0,
		"_ticks": PackedFloat32Array([9, 10]), "_closes": PackedFloat32Array([8])}]})
	t.check(mirror.can_trade("COIN") and mirror.price("COIN") == 10.0, "mirror supports the same UI queries")
	mirror.apply({"type": "delta", "day": 1, "advance": true, "quotes": [["COIN", "COIN", 11.0, 10.0, 10.0, true, false, "Coin"]]})
	t.check(mirror.history("COIN").size() == 3 and not mirror.can_trade("COIN"), "tick appends history and propagates halts")
	mirror.apply({"type": "delta", "day": 2, "advance": false, "quotes": [["COIN", "NEWCO", 1.0, 1.0, 0.0, false, false, "New Coin"]]})
	t.check(mirror.asset("COIN").is_empty() and mirror.price("NEWCO") == 1.0, "relaunch replaces old symbol")
	t.check(mirror.day_history("NEWCO").size() == 2, "day rollover maintains compact daily charts")
	t.check(mirror.history("NEWCO").is_empty(), "relaunch clears the old identity's tick chart")


func test_host_trades_keep_ledgers_and_payouts_separate(t) -> void:
	var ctx := HostContext.new()
	ctx._content = {"assets": [{"symbol": "TEST", "kind": "stock", "class": "dividend", "price": 10.0}]}
	ctx._host_account = "host"
	ctx._active_account = "host"
	ctx.market = load("res://block_exchange/core/market.gd").new()
	ctx.market.setup(ctx._content, 123)
	ctx._load_account("host", {})
	ctx._select_account("host")
	var host_portfolio = ctx.portfolio
	var result := ctx._net_trade(2, {"op": "buy", "args": ["TEST", 100]})
	t.check(result.ok, "guest buys through host validation")
	t.check(ctx.portfolio == host_portfolio and ctx.portfolio.holdings().is_empty(), "host context and ledger restored")
	t.check(ctx._accounts.guest.portfolio.holdings().size() == 1, "only guest owns the purchased shares")
	t.check(ctx.wallets[2].cash == 900 and ctx.wallets[1].cash == 1000, "only guest paid")
	var own: Dictionary = ctx._net_private(2)
	var hosts: Dictionary = ctx._net_private(1)
	t.check(own.portfolio.holdings.size() == 1 and hosts.portfolio.holdings.is_empty(), "private mirrors include only the recipient's ledger")
	t.check(not ctx.achievements.to_save().get("unlocked", {}).has("first_buy"), "host cannot inherit guest's trophy")
	ctx.wallets[2].present = false
	ctx._with_account("guest", func(): ctx._give(55, 5))
	t.check(ctx._accounts.guest.pending == 55 and ctx.wallets[2].paid == 0, "absent owner's payout deferred")
	t.check(ctx._account_save("guest").pending_payout == 55, "deferred payout included in checkpoint")
	ctx.wallets[2].present = true
	ctx._with_account("guest", ctx._flush_pending)
	ctx._with_account("guest", ctx._flush_pending)
	t.check(ctx.wallets[2].paid == 55 and ctx.wallets[1].paid == 0, "pending payout paid exactly once to owner")
	ctx.forged_account = true
	t.check(not ctx._net_trade(2, {"op": "buy", "args": ["TEST", 100]}).ok, "LAN guest cannot trade under host account ID")
	t.check(ctx._net_private(2).is_empty(), "LAN guest cannot read the host's private ledger")
	ctx.free()


func test_every_account_receives_rollovers_rugs_and_liquidations(t) -> void:
	var ctx := HostContext.new()
	ctx.hood = HoodStub.new()
	ctx._content = {"assets": [
		{"symbol": "TEST", "kind": "stock", "class": "dividend", "price": 10.0, "dividend": 0.1},
		{"symbol": "COIN", "kind": "crypto", "class": "meme_coin", "price": 10.0, "rug_chance": 0.0, "moon_chance": 0.0}]}
	ctx._host_account = "host"
	ctx._active_account = "host"
	ctx._exchange_net = PublisherStub.new()
	ctx.market = load("res://block_exchange/core/market.gd").new()
	ctx.market.setup(ctx._content, 123)
	for account: String in ["host", "guest"]: ctx._load_account(account, {})
	ctx._select_account("host")
	ctx._each_account(func():
		ctx.buy("TEST", 100)
		ctx.open_lev("TEST", 100, 2, 1)
		ctx.buy("COIN", 100)
		ctx.open_lev("COIN", 100, 2, -1))
	var host_margin: float = ctx.portfolio.lev_positions()[0].margin
	ctx.wallets[2].present = false
	ctx._on_day_changed(2)
	t.check(ctx._accounts.host.portfolio.lev_positions()[0].margin < host_margin, "host pays daily vig")
	t.check(ctx._accounts.guest.portfolio.lev_positions()[0].margin < host_margin, "absent guest also pays vig")
	t.check(ctx.wallets[1].paid > 0 and ctx._accounts.guest.pending > 0, "host receives dividends and absent guest's dividends accrue")
	ctx.market.asset("COIN").dead = true
	ctx._on_asset_changed("COIN")
	for account: String in ["host", "guest"]:
		var ledger = ctx._accounts[account].portfolio
		t.check(ledger.holdings().size() == 1 and ledger.holdings()[0].symbol == "TEST", "rug removes both owners' spot holdings")
		t.check(ledger.lev_positions().size() == 1 and ledger.lev_positions()[0].symbol == "TEST", "rug settles each owner's short even when absent")
	ctx.market.asset("TEST").price = 0.1
	ctx._each_account(ctx._sweep_liquidations)
	t.check(ctx._accounts.host.portfolio.lev_positions().is_empty() and ctx._accounts.guest.portfolio.lev_positions().is_empty(), "both owners' underwater positions liquidate")
	var owners: Array = ctx.notifications.map(func(row): return row.account)
	t.check(owners.has("host") and owners.has("guest"), "liquidation notifications retain owning account")
	ctx.free()
