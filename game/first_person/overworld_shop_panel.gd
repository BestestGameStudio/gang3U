extends "res://game/first_person/hub_panel.gd"

var _shop: Shop
var _wallet: CurrencyWallet
var _message: Label
var _rows := VBoxContainer.new()
var _refresh: Button


func setup(shop: Shop, wallet: CurrencyWallet) -> void:
	_shop = shop
	_wallet = wallet
	hide()


func _ready() -> void:
	name = "ShopPanel"
	build("Shop")
	_rows.name = "Stock"
	_rows.add_theme_constant_override("separation", 6)
	scrolled_list(content, _rows)
	_message = label("", 22, HUD.MUTED)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_message)
	_refresh = Button.new()
	_refresh.name = "RefreshStock"
	_refresh.add_theme_font_size_override("font_size", 24)
	UiStyle.style_button(_refresh, UiStyle.B_ACCENT, 8)
	_refresh.pressed.connect(_reroll_stock)
	content.add_child(_refresh)


func open() -> void:
	_message.text = "Defeat enemies to earn coins."
	_render_stock()
	super.open()


func _render_stock() -> void:
	subtitle.text = "Wallet  %d coins" % _wallet.balance()
	clear_children(_rows)
	var entries := _shop.stock_entries()
	for entry: ShopEntry in entries:
		_rows.add_child(_stock_row(entry))
	for slot in range(entries.size(), _shop.stock_size):
		_rows.add_child(_stock_row(null))
	var price := _shop.paid_refresh_price()
	_refresh.text = "Reroll stock (%dc)" % price
	var can_reroll := _shop.can_paid_refresh()
	_refresh.disabled = not can_reroll or _wallet.balance() < price
	if not can_reroll:
		_refresh.tooltip_text = "All available goods are already on display."
	elif _refresh.disabled:
		_refresh.tooltip_text = "You need %d more coins." % (price - _wallet.balance())
	else:
		_refresh.tooltip_text = "Draw a new set of spells."


func _stock_row(entry: ShopEntry) -> Control:
	var row := PanelContainer.new()
	row.custom_minimum_size.y = 62
	row.add_theme_stylebox_override("panel", UiStyle.row(UiStyle.B_DIM, 8))
	if entry == null:
		var empty := label("Out of stock", 24, HUD.MUTED)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(empty)
		return row
	var spell := entry.good as Spell
	var contents := HBoxContainer.new()
	contents.add_theme_constant_override("separation", 12)
	row.add_child(contents)
	var icon := SpellIcon.new(40)
	icon.show_spell(spell)
	contents.add_child(icon)
	var spell_label := label(spell.spell_name, 26)
	spell_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	contents.add_child(spell_label)
	var buy := Button.new()
	buy.name = "BuySpell"
	buy.add_theme_font_size_override("font_size", 24)
	buy.text = "Buy  %dc" % entry.price
	buy.custom_minimum_size.x = 110
	buy.disabled = _wallet.balance() < entry.price
	if buy.disabled:
		buy.tooltip_text = "You need %d more coins." % (entry.price - _wallet.balance())
	UiStyle.style_button(buy, UiStyle.B_ACCENT, 6)
	buy.pressed.connect(_buy.bind(entry))
	contents.add_child(buy)
	return row


func _buy(entry: ShopEntry) -> void:
	if _shop.buy(entry):
		_message.text = "%s added to your spellbook." % (entry.good as Spell).spell_name
	else:
		_message.text = "Purchase unavailable."
	_render_stock()
	_close_button.grab_focus()


func _reroll_stock() -> void:
	if _shop.buy_paid_refresh():
		_message.text = "Stock refreshed."
	else:
		_message.text = "Refresh unavailable."
	_render_stock()
	if _refresh.disabled:
		_close_button.grab_focus()
