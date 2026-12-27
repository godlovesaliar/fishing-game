class_name LureData
extends Resource
## A lure or a live bait. Tags (size, depth zone, action, color, prey) are what
## fish score against, so one lure works across many species.

@export var id: StringName
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var is_live_bait: bool = false
@export var price: int = 5
## On the bait shop's shelves (crayfish aren't: you trap them).
@export var sold: bool = true
## The lake whose shop carries it ("" = every shop). Once you've bought one there, the
## other shops stock it too.
@export var home_shop: StringName = &""
## How many you get per purchase (live bait comes by the dozen).
@export var pack_count: int = 1

@export_group("Tags")
@export_enum("tiny", "small", "medium", "large") var size: String = "small"
@export_enum("topwater", "shallow", "mid", "deep", "bottom") var depth_zone: String = "shallow"
@export_enum("walk", "wobble", "flutter", "hop", "drag", "still", "swim") var action: String = "wobble"
@export_enum("natural", "bright", "dark", "metallic") var color_tag: String = "natural"
## "bread": a pinch of bread on the hook. Baitfish and panfish take it, bass don't.
@export_enum("baitfish", "crawfish", "worm", "insect", "frog", "bread", "dough") var prey: String = "baitfish"
@export var weedless: bool = false
@export_enum("treble", "single", "circle") var hook: String = "treble"

@export_group("Physics")
@export var weight_oz: float = 0.25
## Meters per second the lure sinks when not reeled. Negative floats up.
@export var sink_rate: float = 0.6
## Floats on the surface at rest (topwater, shallow cranks).
@export var buoyant: bool = false
## Depth a diving lure reaches while reeled steadily (crankbaits). 0 = none.
@export var dive_depth_m: float = 0.0
## Lift per unit of reel speed (spinnerbaits rise when burned).
@export var reel_lift: float = 0.3

@export_group("Live bait")
@export var uses_bobber: bool = false
@export var swims: bool = false
@export var bait_stamina: float = 60.0
@export var default_bobber_depth_m: float = 1.5

@export_group("Placeholder look")
@export var color_a: Color = Color.WHITE
@export var color_b: Color = Color.GRAY
