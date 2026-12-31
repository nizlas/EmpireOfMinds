# "Give up?" for the 3D match. Holds the player it was opened for: the answer is
# about that player only. Cancel, Escape and the window's cross just close it.
extends ConfirmationDialog

signal give_up_confirmed(actor_id: int)

const FONT_SIZE := 26
const NOBODY := -1

var _actor_id := NOBODY


func _init() -> void:
	name = "GiveUpDialog"
	title = "Give up?"
	ok_button_text = "Give up"
	cancel_button_text = "Cancel"
	for control in [get_label(), get_ok_button(), get_cancel_button()]:
		control.add_theme_font_size_override("font_size", FONT_SIZE)
	get_label().horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_theme_font_size_override("title_font_size", FONT_SIZE)
	confirmed.connect(_on_confirmed)
	visible = false


func ask(state) -> void:
	if state == null or not state.can_give_up():
		return
	_actor_id = state.my_actor_id
	dialog_text = (
		"Do you want to give up? Your opponent wins the match.\n\nGives up: %s\nWins: %s"
		% [state.player_name(_actor_id), state.player_name(state.opponent_of(_actor_id))]
	)
	popup_centered()
	# Enter or Space right after opening must not end the match.
	get_cancel_button().grab_focus()


# Closes a question that no longer applies: the match is over, or another player
# is controlled now.
func refresh(state) -> void:
	if visible and (not state.can_give_up() or state.my_actor_id != _actor_id):
		hide()
	if not visible:
		_actor_id = NOBODY


func _on_confirmed() -> void:
	var actor_id := _actor_id
	_actor_id = NOBODY  # one answer per question
	if actor_id != NOBODY:
		give_up_confirmed.emit(actor_id)
