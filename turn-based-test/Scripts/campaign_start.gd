extends Resource

@export_range(0, 15) var act_3_starting_xp := 6

@export_enum("Act 2:2", "Act 3:3") var starting_act: int = 2

## Choose in game uses the prologue backgrounds until Act I is playable.
@export_enum("Choose in game:-1", "Cassius (Thraex):0", "Fabius (Murmillo):1", "Aurelius (Retiarius):2", "Brutus (Dimachaerus):3", "Decimus (Hoplomachus):4", "Valerius (Secutor):5")
var starting_lanista: int = -1
