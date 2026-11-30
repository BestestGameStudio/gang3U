extends Shop

const CATALOG := preload("res://data/shop/demo_catalog.tres")
const SCHEDULE := preload("res://data/shop/demo_refresh_schedule.tres")
const PANEL := preload("res://game/first_person/overworld_shop_panel.gd")
const RUN_STATE := &"first_person_shop"
const STARTING_COINS := 10
const ENEMY_COINS := 5
const RAPTOR_COINS := 50

var panel: PANEL
var _owns_spell: Callable
var _unlock_spell: Callable


func setup_overworld(owns_spell: Callable, unlock_spell: Callable) -> void:
	_owns_spell = owns_spell
	_unlock_spell = unlock_spell
	setup(CATALOG)
	refresh_schedule = SCHEDULE


func _ready() -> void:
	_wallet = CurrencyWallet.new()
	add_child(_wallet)
	var state: Dictionary = get_tree().root.get_meta(RUN_STATE, {})
	_wallet.set_balance(state.get("coins", STARTING_COINS))
	_paid_refresh_count = state.get("refreshes", 0)
	if state.has("stock"):
		_stock.assign(state["stock"])
	else:
		_reroll_stock()
	_wallet.balance_changed.connect(_save.unbind(1))
	purchased.connect(_save.unbind(1))
	stock_refreshed.connect(_save)
	_save()
	panel = PANEL.new()
	panel.setup(self, _wallet)


func can_grant(good: Resource) -> bool:
	return good is Spell and not _owns_spell.call(good)


func grant(good: Resource) -> bool:
	return can_grant(good) and _unlock_spell.call(good)


func buy(entry: ShopEntry) -> bool:
	return _stock.has(entry) and super.buy(entry)


func on_enemy_defeated() -> void:
	_wallet.add(ENEMY_COINS)


func wallet() -> CurrencyWallet:
	return _wallet


func on_sanctum_victory(coins: int) -> void:
	_wallet.add(coins)
	on_dungeon_victory()


func reset_run() -> void:
	get_tree().root.remove_meta(RUN_STATE)


static func record_raptor_victory(tree: SceneTree) -> void:
	var state: Dictionary = tree.root.get_meta(RUN_STATE, {})
	state["coins"] = int(state.get("coins", STARTING_COINS)) + RAPTOR_COINS
	state["refreshes"] = 0
	state.erase("stock")
	tree.root.set_meta(RUN_STATE, state)


func _save() -> void:
	get_tree().root.set_meta(RUN_STATE, {
		"coins": _wallet.balance(),
		"refreshes": _paid_refresh_count,
		"stock": _stock.duplicate(),
	})
