extends Node3D

# Os cinco grupos também existem na instância usada pela cena de jogo.
func apply_profile(data: Dictionary) -> void:
	$Hat.visible = data.head == 1
	$Hood.visible = data.head == 2
	$Pack.visible = data.pack == 1
	$Lantern.visible = data.tool == 0
	$Axe.visible = data.tool == 1

func rotate_preview(horizontal_pixels: float) -> void:
	rotate_y(horizontal_pixels * .009)
