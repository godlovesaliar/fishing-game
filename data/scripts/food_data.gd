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
## On the shop's shelves (a fish sandwich isn't: you make it at camp).
@export var sold := true
## Game minutes of "well fed" it gives (a fish sandwich: a cooked fish to go).
@export var well_fed_min: float = 0.0
## Made from a fish: in story mode, Turner fish only half fill you until the pond is treated.
@export var fish_meal := false
