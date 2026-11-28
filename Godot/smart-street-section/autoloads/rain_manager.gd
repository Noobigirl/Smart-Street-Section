extends Node

## signal sent connected to GPU particle node. Passes bool 'is_raining' to connected function
signal rain(is_raining:bool)


var is_raining: bool = false
var rain_intensity: float = 1.0
var rain_speed: float = 10.0
