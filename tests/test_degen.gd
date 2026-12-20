extends RefCounted

const Portfolio := preload("../block_exchange/core/portfolio.gd")
const Degen := preload("../block_exchange/ui/degen.gd")

class MarketStub extends RefCounted:
	var quote := 100.0
	var halted := false
	var dead := false
	var _rng := RandomNumberGenerator.new()
	func price(_symbol: String) -> float:
		return quote
	func asset(symbol: String) -> Dictionary:
		if symbol == "MEME":
			return {"symbol": symbol, "price": quote, "halted": false, "dead": false, "kind": "crypto", "class": "meme_coin"}
		return {"symbol": symbol, "price": quote, "halted": halted, "dead": dead, "kind": "stock"}
	func assets() -> Array:
		return [asset("TEST"), {"symbol": "COIN", "kind": "crypto"}]
	func mooning(_symbol: String) -> bool:
		return false

	func can_trade(symbol: String) -> bool:
		return symbol in ["TEST", "COIN", "MEME"] and not halted and not dead

class WalletStub extends RefCounted:
	var funds := 5000
	var earned := 0
	func ready() -> bool:
		return true
	func can_pay() -> bool:
		return true
	func available() -> int:
		return funds
	func take(amount: int) -> bool:
		if amount > funds: return false
		funds -= amount
		return true
	func give(amount: int, profit: int = -1) -> void:
		funds += amount
		earned += amount if profit < 0 else profit

class ToastStub extends RefCounted:
	var messages: Array[String] = []
	func toast(text: String, _tone: int, _duration: float) -> void:
		messages.append(text)

class HoodStub extends RefCounted:
	var ui := ToastStub.new()
	var net := HostStub.new()
	func log_error(_msg, _mod = "") -> void:
		pass

	func t(text: String) -> String:
		return text

class HostStub extends RefCounted:
	func is_host() -> bool:
		return true

class ExchangeStub extends "../block_exchange/main.gd":
	var observed: Array[String] = []
	func can_play() -> bool:
		return true
	func day() -> int:
		return 7
	func _achievement_event(kind: String, _data: Dictionary) -> void:
		observed.append(kind)

class AppStub extends RefCounted:
	var _ctx
	func _t(text: String) -> String:
		return text
	func _money(value: float) -> String:
		return "$%.2f" % value
	func _refresh() -> void:
		pass


func _ledger():
	var p := Portfolio.new()
	p.setup([{"symbol": "TEST", "kind": "stock"}, {"symbol": "COIN", "kind": "crypto"}])
	return p


func _exchange():
	var ctx := ExchangeStub.new()
	ctx.portfolio = _ledger()
	ctx.market = MarketStub.new()
	ctx._wallet = WalletStub.new()
	ctx.hood = HoodStub.new()
	return ctx


func test_long_short_math_and_notional_fees(t) -> void:
	var p = _ledger()
	var long: Dictionary = p.open_lev("TEST", 1000, 5, 1, 100.0)
	var short: Dictionary = p.open_lev("TEST", 1000, 5, -1, 100.0)
	t.near(long.fee, 25.0, 0.000001, "stock opening fee on deposit notional")
	t.near(p.lev_value(long.id, 110.0), 1462.5, 0.000001, "5x long gains on price rise")
	t.near(p.lev_value(short.id, 90.0), 1462.5, 0.000001, "5x short gains on price fall")
	t.near(p.lev_value(long.id, 90.0), 487.5, 0.000001, "long loses on price fall")
	t.near(p.lev_value(short.id, 110.0), 487.5, 0.000001, "short loses on price rise")
	t.near(p.lev_value(long.id, 1.0), 0.0, 0.000001, "long cannot owe money")
	t.near(p.lev_value(short.id, 500.0), 0.0, 0.000001, "short cannot owe money")
	var closed: Dictionary = p.close_lev(long.id, 110.0)
	t.near(closed.fee, 24.375, 0.000001, "closing fee uses current collateral notional")
	t.near(closed.payout, 1438.125, 0.000001, "closing fee subtracted")
	t.near(closed.profit, 438.125, 0.000001, "profit includes opening fee")
	t.near(p.open_lev("COIN", 1000, 10, 1, 10.0).fee, 150.0, 0.000001, "crypto fee on leveraged notional")
	t.near(p.open_lev("TEST", 10, 2, 1, 10.0).fee, 1.0, 0.000001, "minimum fee applies")


func test_same_side_and_leverage_stack(t) -> void:
	var p = _ledger()
	var first: Dictionary = p.open_lev("TEST", 1000, 5, 1, 100.0)
	var second: Dictionary = p.open_lev("TEST", 500, 5, 1, 120.0)
	t.check(second.id == first.id and second.stacked and p.lev_positions().size() == 1, "same asset, side and leverage stack")
	var row: Dictionary = p.lev_positions()[0]
	t.near(row.cost_basis, 1500.0, 0.000001, "stacked basis adds deposits")
	# Separately: 975 at 100 and 487.5 at 120. Their sum must match at any price.
	for quote: float in [90.0, 110.0, 130.0]:
		var apart := 975.0 * (1.0 + 5.0 * (quote / 100.0 - 1.0)) + 487.5 * (1.0 + 5.0 * (quote / 120.0 - 1.0))
		t.near(p.lev_value(first.id, quote), apart, 0.000001, "stacked value equals the separate positions")
	p.open_lev("TEST", 1000, 10, 1, 100.0)
	p.open_lev("TEST", 1000, 5, -1, 100.0)
	t.check(p.lev_positions().size() == 3, "other leverage or side stays separate")


func test_liquidation_threshold_halts_and_idempotence(t) -> void:
	var p = _ledger()
	var m := MarketStub.new()
	p.open_lev("TEST", 1000, 10, 1, 100.0)
	m.quote = 91.01
	t.check(p.liquidations(m).is_empty(), "above ten percent stays open")
	m.quote = 91.0
	m.halted = true
	t.check(p.liquidations(m).is_empty(), "halt postpones liquidation")
	m.halted = false
	var results: Array = p.liquidations(m)
	t.check(results.size() == 1 and p.lev_positions().is_empty(), "exact ten percent closes at zero")
	t.near(results[0].loss, 1000.0, 0.000001, "notification reports original deposit lost")
	t.near(p.stats().realized_profit, -1000.0, 0.000001, "liquidation loses all original basis")
	t.check(p.liquidations(m).is_empty(), "liquidation cannot happen twice")
	p.open_lev("TEST", 1000, 5, -1, 100.0)
	m.quote = 118.0
	t.check(p.liquidations(m).size() == 1, "short liquidates at its adverse threshold")


func test_vig_shrinks_margin_and_retains_original_basis(t) -> void:
	var p = _ledger()
	var opened: Dictionary = p.open_lev("TEST", 1000, 10, 1, 100.0)
	t.check(p.charge_vig() == 48, "vig report rounds up 47.50")
	t.near(p.lev_positions()[0].margin, 902.5, 0.000001, "vig is 0.5 percent current notional")
	t.near(p.lev_positions()[0].cost_basis, 1000.0, 0.000001, "vig never reduces original basis")
	t.near(p.lev_value(opened.id, 100.0), 902.5, 0.000001, "vig reduces live equity")
	var closed: Dictionary = p.close_lev(opened.id, 100.0)
	t.near(closed.profit, -142.625, 0.000001, "realized loss includes both fees and vig")
	t.check(p.charge_vig() == 0, "closed positions owe no vig")


func test_rugs_long_zero_short_capped_and_not_liquidated(t) -> void:
	var p = _ledger()
	var m := MarketStub.new()
	var long: Dictionary = p.open_lev("COIN", 1000, 5, 1, 100.0)
	var short: Dictionary = p.open_lev("COIN", 1000, 5, -1, 100.0)
	m.quote = 0.0
	m.dead = true
	t.check(p.liquidations(m).is_empty(), "dead coins use rug settlement instead")
	t.near(p.lev_value(short.id, 0.0), 5550.0, 0.000001, "rug short capped at net margin times six")
	t.near(p.close_lev(long.id, 0.0).payout, 0.0, 0.000001, "rug long pays zero")
	var closed: Dictionary = p.close_lev(short.id, 0.0)
	t.near(closed.payout, 5480.625, 0.000001, "rug short receives capped value less closing fee")
	t.near(closed.profit, 4480.625, 0.000001, "rug short profit retains original deposit basis")
	t.check(not p.close_lev(short.id, 0.0).ok, "rug payout cannot repeat")


func test_save_roundtrip_and_m1_compatibility(t) -> void:
	var p = _ledger()
	p.current_day = 12
	var first: Dictionary = p.open_lev("COIN", 1000, 2, -1, 12.5)
	p.charge_vig()
	p.buy("TEST", 100, 10.0)
	var restored := Portfolio.new()
	restored.from_save(JSON.parse_string(JSON.stringify(p.to_save())))
	t.check(JSON.stringify(p.to_save()) == JSON.stringify(restored.to_save()), "JSON restores leverage, day, ids and all M1 data")
	t.check(restored.lev_positions()[0].opened_day == 12, "entry day is saved")
	var copy: Array = restored.lev_positions()
	copy[0].margin = 1.0
	t.check(restored.lev_positions()[0].margin != 1.0, "public leverage rows are copies")
	t.check(restored.open_lev("COIN", 100, 2, 1, 10.0).id != first.id, "restored ids cannot collide")
	var old: Dictionary = p.to_save()
	old.version = 1
	for key: String in ["leverage", "next_lev_id", "lev_day"]:
		old.erase(key)
	restored.from_save(old)
	t.check(restored.lev_positions().is_empty() and restored.holdings().size() == 1, "M1 save keeps spot holdings and starts without leverage")


func test_value_and_stats_include_leverage(t) -> void:
	var p = _ledger()
	var m := MarketStub.new()
	p.buy("TEST", 1000, 100.0)
	var opened: Dictionary = p.open_lev("TEST", 1000, 2, 1, 100.0)
	t.near(p.value(m), 1985.0, 0.000001, "value adds spot and leveraged equity")
	t.check(p.stats().trades == 2 and p.stats().leveraged_positions == 1, "stats count open leverage trades and positions")
	var closed: Dictionary = p.close_lev(opened.id, 110.0)
	t.near(p.stats().realized_profit, closed.profit, 0.000001, "leverage closing profit counts in realized")
	t.near(p.stats().best_trade, closed.profit, 0.000001, "leverage participates in best trade")
	t.check(p.stats().trades == 3 and p.stats().leveraged_positions == 0, "closing updates trade and active count")


func test_invalid_leverage_is_atomic(t) -> void:
	var p = _ledger()
	var before := JSON.stringify(p.to_save())
	for args: Array in [["NOPE", 100, 2, 1, 10.0], ["TEST", 0, 2, 1, 10.0], ["TEST", 1, 2, 1, 10.0], ["TEST", 100, 3, 1, 10.0], ["TEST", 100, 2, 0, 10.0], ["TEST", 100, 2, 1, NAN]]:
		t.check(not p.callv("open_lev", args).ok, "invalid leverage request rejected")
	t.check(before == JSON.stringify(p.to_save()), "invalid opens leave ledger unchanged")
	var opened: Dictionary = p.open_lev("TEST", 100, 2, 1, 10.0)
	before = JSON.stringify(p.to_save())
	t.check(not p.close_lev(opened.id, INF).ok and not p.close_lev(opened.id, -1).ok, "invalid closes rejected")
	t.check(before == JSON.stringify(p.to_save()), "invalid closes leave ledger unchanged")


func test_ctx_wallet_halts_trial_copy_and_day_flows(t) -> void:
	var ctx = _exchange()
	ctx.market.halted = true
	t.check(not ctx.open_lev("TEST", 1000, 5, 1).ok, "ctx refuses opening during halt")
	ctx.market.halted = false
	var before := JSON.stringify(ctx.portfolio.to_save())
	t.check(not ctx.open_lev("TEST", 10000, 5, 1).ok, "failed wallet debit rejects open")
	t.check(before == JSON.stringify(ctx.portfolio.to_save()), "wallet rejection does not create a position")
	var opened: Dictionary = ctx.open_lev("TEST", 1000, 5, 1)
	t.near(ctx.day_pnl(), -25.0, 0.000001, "margin inflow is excluded from day profit")
	t.check(ctx._wallet.funds == 4000 and ctx.portfolio.lev_positions()[0].opened_day == 7, "ctx debits exact margin and stamps day")
	ctx.market.halted = true
	t.check(not ctx.close_lev(opened.id).ok and ctx._wallet.funds == 4000, "ctx refuses closing during halt")
	ctx.market.halted = false
	ctx.market.quote = 110.0
	var closed: Dictionary = ctx.close_lev(opened.id)
	t.check(closed.payout == 1438 and ctx._wallet.funds == 5438, "payout floors at wallet boundary")
	t.check(ctx._wallet.earned == 438, "earned money is positive profit only")
	t.near(ctx.day_pnl(), 438.0, 0.000001, "closing outflow leaves correct realized daily profit")
	t.check(ctx.observed == ["open_lev", "close_lev"], "achievement hooks observe trades")
	ctx.free()


func test_ctx_rug_and_liquidation_settle_once(t) -> void:
	var ctx = _exchange()
	ctx.open_lev("TEST", 1000, 5, -1)
	ctx.market.dead = true
	ctx.market.quote = 0.0
	ctx._sweep_dead()
	var money: int = ctx._wallet.funds
	t.check(money > 9000 and ctx.portfolio.lev_positions().is_empty(), "lev-only rug found and short paid")
	ctx._sweep_dead()
	t.check(ctx._wallet.funds == money, "rug settlement is idempotent")
	ctx.market.dead = false
	ctx.market.quote = 100.0
	ctx.open_lev("TEST", 1000, 10, 1)
	ctx.market.quote = 90.0
	ctx._sweep_liquidations()
	t.check(ctx.hood.ui.messages.has("LIQUIDATED."), "missing flavor falls back safely")
	t.check(ctx.observed.has("liquidated"), "liquidation achievement hook fires")
	t.check(ctx.portfolio.lev_positions().is_empty(), "ctx liquidations close without payout")
	ctx.market.quote = 100.0
	ctx._content = {"flavor": {"liquidation": ["{SYMBOL} got cooked."]}}
	ctx.open_lev("TEST", 1000, 10, 1)
	ctx.market.quote = 90.0
	ctx._sweep_liquidations()
	t.check(ctx.hood.ui.messages.has("TEST got cooked."), "liquidation fills ticker placeholder")
	ctx.free()


func test_pending_feedback_waits_for_matching_host_result(t) -> void:
	var ctx = _exchange()
	var app := AppStub.new()
	app._ctx = ctx
	var feedback := Label.new()
	t.root.add_child(feedback)
	var degen := Degen.new()
	degen._listen_result(app, feedback, true)
	degen._show_result(app, feedback, {"ok": true, "pending": true, "request_id": 42}, true)
	t.check(feedback.text == "Sending to host...", "pending request never claims successful opening")
	ctx.trade_result.emit({"op": "open_lev", "request_id": 41, "ok": true, "fee": 25.0})
	t.check(feedback.text == "Sending to host...", "unrelated response cannot resolve pending request")
	ctx.trade_result.emit({"op": "open_lev", "request_id": 42, "ok": true, "fee": 25.0})
	t.check(feedback.text == "Position open. Fee $25.00.", "matching host result shows actual fee")
	# The runner executes in SceneTree._initialize, before root enters the tree.
	feedback.tree_exiting.emit()
	feedback.free()
	t.check(ctx.get_signal_connection_list("trade_result").is_empty(), "leaving page disconnects result listener")
	ctx.free()


func test_ctx_refuses_meme_leverage(t) -> void:
	var ctx = _exchange()
	var funds: int = ctx._wallet.funds
	var result: Dictionary = ctx.open_lev("MEME", 1000, 10, 1)
	t.check(not result.ok and String(result.error).contains("meme"), "meme coins are spot only")
	t.check(ctx._wallet.funds == funds and ctx.portfolio.lev_positions().is_empty(), "refused open moves no money")
	ctx.free()
