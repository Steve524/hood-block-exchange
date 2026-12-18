extends RefCounted

## The sole game-money boundary. Cash first, bank second; payouts cannot
## overflow the inventory because they go to the household bank.
var _state: Object
var _net: Object
var _player: Callable


func _init(state: Object = null, net: Object = null, player: Callable = Callable()) -> void:
	_state = state
	_net = net
	_player = player


## Can take money (needs the local player, whose pockets hold the cash).
func ready() -> bool:
	return can_pay() and _player.is_valid() and is_instance_valid(_player.call())


## Can pay into the bank (host only; no player body needed).
func can_pay() -> bool:
	if not is_instance_valid(_state) or not is_instance_valid(_net) or not _net.has_method("is_host"):
		return false
	if not bool(_net.call("is_host")):
		return false
	for method: String in ["cash_count", "bank_balance", "try_spend", "bank_try_spend", "bank_add", "note_earned"]:
		if not _state.has_method(method):
			return false
	return true


func available() -> int:
	if not ready():
		return 0
	return maxi(0, int(_state.call("cash_count", _player.call()))) + maxi(0, int(_state.call("bank_balance")))


func take(amount: int) -> bool:
	if amount <= 0 or not ready() or available() < amount:
		return false
	var player: Variant = _player.call()
	var cash := mini(amount, maxi(0, int(_state.call("cash_count", player))))
	if cash > 0 and not bool(_state.call("try_spend", cash, player)):
		return false
	if amount > cash and not bool(_state.call("bank_try_spend", amount - cash)):
		# An unexpected bank failure must not swallow the already taken cash.
		if cash > 0:
			_state.call("bank_add", cash, false)
		return false
	return true


## One argument means all is earnings (dividends). Sales pass only their
## positive profit, so returned principal does not inflate achievements.
func give(amount: int, earned_amount: int = -1) -> void:
	if amount <= 0 or not can_pay():
		return
	_state.call("bank_add", amount, false)
	var earned := amount if earned_amount < 0 else clampi(earned_amount, 0, amount)
	if earned > 0:
		_state.call("note_earned", earned)
