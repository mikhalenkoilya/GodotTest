@tool
class_name NeuralEvaluator
extends Resource

# Immutable after loading. The output is always from the friendly side.
const Encoder = preload("res://Scripts/battle_encoder.gd")
const NATIVE_CLASS := &"NativeNeuralPredictor"

var _predictor: RefCounted
var _setup_lock := Mutex.new()

@export_storage var version: int:
	set(value):
		version = value
		_predictor = null
@export_storage var w1: PackedFloat32Array:
	set(value):
		w1 = value
		_predictor = null
@export_storage var b1: PackedFloat32Array:
	set(value):
		b1 = value
		_predictor = null
@export_storage var w2: PackedFloat32Array:
	set(value):
		w2 = value
		_predictor = null
@export_storage var b2: PackedFloat32Array:
	set(value):
		b2 = value
		_predictor = null
@export_storage var w3: PackedFloat32Array:
	set(value):
		w3 = value
		_predictor = null
@export_storage var b3: PackedFloat32Array:
	set(value):
		b3 = value
		_predictor = null

func valid() -> bool:
	var h1 := b1.size()
	var h2 := b2.size()
	return (version == 1 and h1 > 0 and h2 > 0 and w1.size() == Encoder.SIZE * h1
		and w2.size() == h1 * h2 and w3.size() == h2 and b3.size() == 1)

# A loaded model can be shared by multiple planners. Build it once and only
# publish a completely configured instance. Direct prediction tools use this too.
func prepare() -> bool:
	_setup_lock.lock()
	if _predictor == null and valid() and ClassDB.class_exists(BattleState.GRID_CLASS) \
			and ClassDB.class_exists(NATIVE_CLASS) and ClassDB.can_instantiate(NATIVE_CLASS):
		var candidate: RefCounted = ClassDB.instantiate(NATIVE_CLASS)
		if candidate and candidate.configure(Encoder.SIZE, w1, b1, w2, b2, w3, b3):
			_predictor = candidate
	var ready := _predictor != null
	_setup_lock.unlock()
	return ready

func supports(state: BattleState) -> bool:
	return Encoder.supports(state) and prepare()

func evaluate(state: BattleState) -> float:
	if state.result != BattleState.Result.ONGOING:
		return 1.0 if state.result == BattleState.Result.FRIENDLY_WIN else -1.0
	return predict(Encoder.encode(state))

func predict(x: PackedFloat32Array) -> float:
	if _predictor == null and not prepare():
		push_error("Native neural prediction unavailable or model invalid")
		return NAN
	return _predictor.predict(x)
