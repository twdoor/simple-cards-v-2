## Live handle returned synchronously by container transfers and [method Card.tween_to].
##
## Ownership and layout changes are already committed before the handle is
## returned. Ignore the handle for fire-and-forget moves, inspect [member ok] /
## [member cards] immediately, or call [code]await transfer.wait()[/code] when
## subsequent logic depends on arrival.
class_name CardTransfer extends RefCounted

## Emitted once every card in this transfer has been launched.
## Deferred by one frame on non-staggered and rejected transfers so
## [code]await transfer.launched[/code] never deadlocks.
signal launched()

## Emitted once every card in this transfer has settled or been cancelled.
## Deferred by one frame on instant and rejected transfers so
## [code]await transfer.finished[/code] never deadlocks.
signal finished()

## [code]true[/code] if the transfer moved at least one card (or all cards for
## atomic operations such as group moves, swaps, and reorders).
var ok: bool = false

## Cards moved by this transfer, in order.
var cards: Array[Card] = []

## Number of cards moved by this transfer.
var count: int:
	get:
		return cards.size()

## [code]true[/code] once every card in this transfer has launched (or stopped
## on rejection/teardown). Immediately [code]true[/code] for non-staggered transfers.
var is_launched: bool = false

## [code]true[/code] once every card has settled, been cancelled, or the
## transfer was instant/rejected.
var is_finished: bool = false

## [code]true[/code] if every moved card arrived without being cancelled,
## replaced, or freed.
var arrived: bool = false

var _pending: int = 0
var _all_arrived: bool = true
var _sealed: bool = false


## Waits until every card in this transfer has launched and returns [member ok].
## Returns immediately with zero frame delay when [member is_launched] is already [code]true[/code].
func wait_launched() -> bool:
	if not is_launched:
		await launched
	return ok


## Waits until every card in this transfer finishes moving and returns [member arrived].
## Returns immediately with zero frame delay when [member is_finished] is already [code]true[/code].
func wait() -> bool:
	if not is_finished:
		await finished
	return arrived


static func _rejected() -> CardTransfer:
	var transfer := CardTransfer.new()
	transfer.ok = false
	transfer.is_launched = true
	transfer.is_finished = true
	transfer.arrived = false
	transfer._sealed = true
	transfer._emit_launched_deferred.call_deferred()
	transfer._emit_finished_deferred.call_deferred()
	return transfer


func _mark_launched(defer_signal: bool = true) -> void:
	if is_launched:
		return
	is_launched = true
	if defer_signal:
		_emit_launched_deferred.call_deferred()
	else:
		launched.emit()


func _attach_move(move: CardMotion.Move) -> void:
	if move.done:
		_all_arrived = _all_arrived and move.arrived
		return
	_pending += 1
	move.finished.connect(_on_move_finished.bind(move), CONNECT_ONE_SHOT)


func _mark_interrupted() -> void:
	_all_arrived = false


func _seal(defer_signal: bool = true) -> void:
	_sealed = true
	if _pending == 0:
		is_finished = true
		arrived = ok and _all_arrived
		if defer_signal:
			_emit_finished_deferred.call_deferred()
		else:
			finished.emit()


func _on_move_finished(move: CardMotion.Move) -> void:
	if not move.arrived:
		_all_arrived = false
	_pending = maxi(0, _pending - 1)
	if _sealed and _pending == 0 and not is_finished:
		is_finished = true
		arrived = ok and _all_arrived
		finished.emit()


func _emit_launched_deferred() -> void:
	launched.emit()


func _emit_finished_deferred() -> void:
	finished.emit()
