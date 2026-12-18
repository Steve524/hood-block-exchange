extends RefCounted

const Portfolio := preload("../block_exchange/core/portfolio.gd")
const Wallet := preload("../block_exchange/core/wallet.gd")
const Store := preload("../block_exchange/core/store.gd")

class MarketStub extends RefCounted:
	var quote := 100.0
	func price(_symbol: String) -> float:
		return quote
	func asset(symbol: String) -> Dictionary:
		return {"symbol": symbol, "price": quote, "class": "dividend", "dividend": 0.002}

class MoneyStub extends RefCounted:
	var cash := 45
	var bank := 2000
	var earned := 0
	var host := true
	var fail_bank := false
	func is_host() -> bool:
		return host
	func cash_count(_player) -> int:
		return cash
	func bank_balance() -> int:
		return bank
	func try_spend(amount: int, _player) -> bool:
		if cash < amount:
			return false
		cash -= amount
		return true
	func bank_try_spend(amount: int) -> bool:
		if fail_bank or bank < amount:
			return false
		bank -= amount
		return true
	func bank_add(amount: int, count_earned: bool) -> void:
		bank += amount
		if count_earned:
			earned += amount
	func note_earned(amount: int) -> void:
		earned += amount

class SaveStub extends RefCounted:
	var enabled := true
	var slot_index := 1
	var path := "user://blockx_portfolio_test_slot.json"
	var _snapshot: Dictionary = {}

class PocketPlayer extends RefCounted:
	var cash := 100

class PersonalMoneyStub extends MoneyStub:
	func cash_count(player) -> int:
		return player.cash
	func try_spend(amount: int, player) -> bool:
		if player.cash < amount: return false
		player.cash -= amount
		return true
	func add_money(amount: int, player, count_earned: bool = true) -> void:
		player.cash += amount
		if count_earned: earned += amount


func _ledger():
	var p := Portfolio.new()
	p.setup([{"symbol": "TEST", "kind": "stock"}, {"symbol": "COIN", "kind": "crypto"}])
	return p


func test_buy_sell_fees(t) -> void:
	var p = _ledger()
	var result: Dictionary = p.buy("TEST", 1000, 100.0)
	t.check(result.ok, "stock buy succeeds")
	t.near(result.fee, 5.0, 0.000001, "stock fee is 0.5 percent")
	t.near(result.shares, 9.95, 0.000001, "fee comes from buy budget")
	result = p.sell("TEST", result.shares, 120.0)
	t.near(result.fee, 5.97, 0.000001, "sell fee uses gross")
	t.near(result.proceeds, 1188.03, 0.000001, "net proceeds")
	t.near(result.profit, 188.03, 0.000001, "profit includes both fees")
	t.check(p.holdings().is_empty(), "full sale removes position")
	t.near(p.stats().realized_profit, 188.03, 0.000001, "realized profit")
	t.near(p.buy("COIN", 1000, 100.0).fee, 15.0, 0.000001, "crypto fee is 1.5 percent")
	t.near(p.sell("COIN", 1.0, 100.0).fee, 1.5, 0.000001, "crypto sale fee")
	t.near(p.buy("TEST", 10, 100.0).fee, 1.0, 0.000001, "minimum fee")


func test_average_basis_partial_sale(t) -> void:
	var p = _ledger()
	p.buy("TEST", 100, 10.0)
	p.buy("TEST", 100, 20.0)
	var row: Dictionary = p.holdings()[0]
	t.near(row.shares, 14.85, 0.000001, "fractional buys add")
	t.near(row.cost_basis, 200.0, 0.000001, "basis includes fees")
	t.near(row.avg_price, 200.0 / 14.85, 0.000001, "weighted average cost")
	var result: Dictionary = p.sell("TEST", 4.95, 30.0)
	t.near(result.profit, 147.5 - 200.0 / 3.0, 0.000001, "partial sale realizes proportional basis")
	row = p.holdings()[0]
	t.near(row.shares, 9.9, 0.000001, "remaining shares")
	t.near(row.cost_basis, 400.0 / 3.0, 0.000001, "remaining basis")
	t.near(row.avg_price, 200.0 / 14.85, 0.000001, "selling preserves average")
	t.near(p.value(MarketStub.new()), 990.0, 0.000001, "market value uses live price")


func test_invalid_trades_do_not_mutate(t) -> void:
	var p = _ledger()
	t.check(not p.buy("NOPE", 100, 1.0).ok, "unknown asset rejected")
	t.check(not p.buy("TEST", 1, 1.0).ok, "fee-only buy rejected")
	t.check(not p.buy("TEST", -2, 1.0).ok, "negative buy rejected")
	t.check(not p.buy("TEST", 100, NAN).ok, "NaN price rejected")
	p.buy("TEST", 100, 10.0)
	var before := JSON.stringify(p.to_save())
	t.check(not p.sell("TEST", 100.0, 10.0).ok, "overselling rejected")
	t.check(not p.sell("TEST", INF, 10.0).ok, "infinite shares rejected")
	t.check(not p.sell("TEST", 0.01, 0.01).ok, "tiny sale cannot cover fee")
	t.check(before == JSON.stringify(p.to_save()), "failed sales leave ledger alone")


func test_dividends_carry_and_rug(t) -> void:
	var p = _ledger()
	var m := MarketStub.new()
	p.buy("TEST", 100, 100.0)
	for i in 5:
		t.check(p.pay_dividends(m) == 0, "small dividends carry fractional dollars")
	t.check(p.pay_dividends(m) == 1, "fractions eventually pay a dollar")
	t.check(p.stats().dividends_earned == 1, "dividend stat counts actual payout")
	p.buy("COIN", 1000, 100.0)
	p.on_dead("COIN")
	t.check(p.holdings().size() == 1, "rug wipes only affected position")
	t.near(p.stats().realized_profit, -1000.0, 0.000001, "rug realizes full cost")
	t.near(p.stats().worst_trade, -1000.0, 0.000001, "rug recorded as loss")
	p.on_dead("COIN")
	t.near(p.stats().realized_profit, -1000.0, 0.000001, "repeat death cannot double loss")


func test_save_round_trip(t) -> void:
	var p = _ledger()
	p.buy("TEST", 500, 25.0)
	p.buy("COIN", 500, 10.0)
	p.sell("TEST", 2.0, 50.0)
	p.pay_dividends(MarketStub.new())
	var data: Dictionary = JSON.parse_string(JSON.stringify(p.to_save()))
	var restored := Portfolio.new()
	restored.from_save(data)
	t.check(JSON.stringify(restored.to_save()) == JSON.stringify(p.to_save()), "JSON round trip restores positions, fees, stats and carry")
	t.near(restored.buy("COIN", 1000, 10.0).fee, 15.0, 0.000001, "restored crypto keeps fee kind")
	var copy: Dictionary = restored.to_save()
	copy.holdings[0].shares = 999999.0
	t.check(restored.holdings()[0].shares != 999999.0, "save data cannot mutate live ledger")


func test_relaunched_ticker_keeps_crypto_fee(t) -> void:
	var p = _ledger()
	p.buy("COIN", 100, 10.0)
	p.on_dead("COIN")
	p.setup([{"symbol": "NEWCO", "kind": "crypto"}, {"symbol": "TEST", "kind": "stock"}])
	var bought: Dictionary = p.buy("NEWCO", 1000, 0.5)
	t.check(bought.ok, "new ticker can be bought after relaunch")
	t.near(bought.fee, 15.0, 0.000001, "relaunched coin pays crypto fees")


func test_wallet_cash_first_bank_payout_profit_only(t) -> void:
	var state := MoneyStub.new()
	var player := RefCounted.new()
	var w := Wallet.new(state, state, func(): return player)
	t.check(w.available() == 2045, "available includes bank and pocket")
	t.check(w.take(100), "buy can combine sources")
	t.check(state.cash == 0 and state.bank == 1945, "cash spent first")
	w.give(120, 20)
	t.check(state.bank == 2065 and state.earned == 20, "only sale profit counts as earned")
	w.give(5)
	t.check(state.earned == 25, "all dividends count as earned")
	state.host = false
	t.check(w.available() == 0 and not w.take(1), "clients cannot spend")
	w.give(1000)
	t.check(state.bank == 2070, "clients cannot receive payouts")


func test_wallet_failed_bank_refunds_cash(t) -> void:
	var state := MoneyStub.new()
	var player := RefCounted.new()
	var w := Wallet.new(state, state, func(): return player)
	state.fail_bank = true
	t.check(not w.take(100), "bank rejection propagates")
	t.check(state.cash + state.bank == 2045, "failed split payment does not lose money")
	t.check(state.earned == 0, "refund is not earnings")


func test_store_slot_restart_and_new_game(t) -> void:
	var save := SaveStub.new()
	var store := Store.new(save, "portfolio_unit_test")
	store.open_slot()
	var p = _ledger()
	p.buy("COIN", 100, 10.0)
	save._snapshot = {"saved_at": 100, "household": {"day": 1, "bank": 20}, "players": {}}
	_write_game(save)
	t.check(store.checkpoint({"day": 1}, p.to_save(), [{"headline": "First"}], 1), "checkpoint writes")
	var reopened := Store.new(save, "portfolio_unit_test")
	var loaded := reopened.open_slot()
	var restored := Portfolio.new()
	restored.from_save(loaded.get("portfolio", {}))
	t.check(JSON.stringify(restored.to_save()) == JSON.stringify(p.to_save()), "new store instance restores same slot")
	t.check(Store.new(save, "different_account").open_slot().is_empty(), "another account cannot inherit holdings")
	var first_path := save.path
	save.path = "user://blockx_portfolio_test_other_slot.json"
	save.slot_index = 2
	_write_game(save)
	t.check(Store.new(save, "portfolio_unit_test").open_slot().is_empty(), "another slot cannot inherit holdings")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save.path))
	save.path = first_path
	save.slot_index = 1
	# Keep the earlier checkpoint while the next game write is still in flight.
	save._snapshot["saved_at"] = 200
	var news: Array = []
	for i in 60:
		news.append({"headline": "Item %d" % i})
	t.check(store.checkpoint({"day": 2}, {}, news, 2), "second checkpoint writes")
	t.check(Store.new(save, "portfolio_unit_test").open_slot().get("last_day") == 1, "older disk save matches previous checkpoint")
	_write_game(save)
	var latest := Store.new(save, "portfolio_unit_test").open_slot()
	t.check(latest.get("last_day") == 2, "completed game save matches latest checkpoint")
	t.check(latest.get("news", []).size() == 50 and latest.news[0].headline == "Item 0", "feed keeps latest 50 in order")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save.path))
	t.check(Store.new(save, "portfolio_unit_test").open_slot().is_empty(), "reused deleted slot starts fresh")
	save.enabled = false
	t.check(not store.checkpoint({}, {}, [], 1), "no-save games never persist")


func _write_game(save) -> void:
	var file := FileAccess.open(save.path, FileAccess.WRITE)
	file.store_string(JSON.stringify(save._snapshot))
	file.close()


func test_dust_position_can_close(t) -> void:
	var p = _ledger()
	p.buy("TEST", 100, 10.0)
	var shares: float = p.holdings()[0].shares
	t.check(not p.sell("TEST", shares / 2.0, 0.01).ok, "partial dust sale still refused")
	var result: Dictionary = p.sell("TEST", shares, 0.01)
	t.check(result.ok, "full dust close allowed")
	t.near(result.proceeds, 0.0, 0.000001, "dust close pays nothing")
	t.check(p.holdings().is_empty(), "dust position removed")


func test_store_refuses_unknown_save_shape(t) -> void:
	var save := SaveStub.new()
	save.path = "user://blockx_portfolio_test_shape.json"
	var store := Store.new(save, "shape_test")
	t.check(store.healthy(), "normal save internals are healthy")
	store.open_slot()
	save._snapshot = {"renamed_at": 5, "family": {"bank": 1}}
	_write_game(save)
	t.check(not store.checkpoint({"day": 1}, {}, [], 1), "unknown shape is not checkpointed")
	t.check(store.last_error != "", "unknown shape reports an error")
	t.check(Store.new(save, "shape_test").open_slot().is_empty(), "unknown shape never matches a checkpoint")
	save.slot_index = 0
	t.check(not store.healthy(), "saving on without a slot is unhealthy")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save.path))


func test_wallet_coop_personal_money(t) -> void:
	var state := PersonalMoneyStub.new()
	var host := PocketPlayer.new()
	var guest := PocketPlayer.new()
	var wallet := Wallet.new(state, state, func(): return guest, true)
	t.check(wallet.available() == 100, "co-op excludes the shared bank")
	t.check(not wallet.take(101), "bank cannot cover a personal purchase")
	t.check(wallet.take(80), "host can spend authenticated guest's cash")
	t.check(guest.cash == 20 and host.cash == 100 and state.bank == 2000, "other players and bank untouched")
	wallet.give(90, 10)
	t.check(guest.cash == 110 and state.bank == 2000, "sale returns to the same pocket")
	t.check(state.earned == 10, "only positive sale profit counts as earned")
	wallet.give(5)
	t.check(state.earned == 15, "personal dividends count as earned")
	state.host = false
	t.check(not wallet.take(1) and not wallet.can_pay(), "client cannot mutate any pocket")
	state.host = true
	var missing := Wallet.new(state, state, func(): return null, true)
	t.check(not missing.ready() and not missing.can_pay(), "absent player's payout must wait")


func test_store_per_player_and_m1_migration(t) -> void:
	var save := SaveStub.new()
	save.path = "user://blockx_coop_test_slot.json"
	save._snapshot = {"saved_at": 300, "household": {"day": 3}, "players": {"host": {}, "guest": {}}}
	_write_game(save)
	var host = _ledger()
	var guest = _ledger()
	host.buy("TEST", 100, 10.0)
	guest.buy("COIN", 500, 50.0)
	var host_data: Dictionary = host.to_save()
	var guest_data: Dictionary = guest.to_save()
	guest_data["achievements"] = {"unlocked": ["first_buy"]}
	guest_data["pending_payout"] = 20
	var players := {"host": host_data, "guest": guest_data}
	var store := Store.new(save, "host")
	store.open_slot()
	t.check(store.checkpoint({"day": 3}, host_data, [], 3, players), "all player ledgers checkpoint together")
	var loaded := Store.new(save, "host").open_slot()
	t.check(JSON.stringify(loaded.portfolios) == JSON.stringify(JSON.parse_string(JSON.stringify(players))), "per-player holdings, trophies and owed payouts round trip")
	var m1 := Store.player_data({"portfolio": host_data}, "host")
	t.check(m1.size() == 1 and m1.has("host") and not m1.has("guest"), "M1 holdings migrate only to host")
	m1.host.holdings.clear()
	t.check(not host_data.holdings.is_empty(), "migration does not alias old ledger")
	# Exercise migration through the real disk checkpoint reader as well.
	var file_data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(store._file_path))
	file_data.checkpoints[0].data.erase("portfolios")
	var file := FileAccess.open(store._file_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(file_data))
	file.close()
	loaded = Store.new(save, "host").open_slot()
	t.check(loaded.portfolios.size() == 1 and loaded.portfolios.has("host"), "M1 sidecar is accepted by open_slot")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save.path))
