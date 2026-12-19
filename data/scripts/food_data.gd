class_name FoodData
extends Resource
## Trip food carried in your pack: eat it at any time, no cooking needed.

@export var id: StringName
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var price: int = 3
## How much it fills you (0..100 scale) and the energy it gives.
@export var fullness: float = 20.0
@export var energy: float = 5.0
## Drunk, not eaten (coffee): the menus say "Drink". A negative fullness makes you hungrier.
@export var drink := false
