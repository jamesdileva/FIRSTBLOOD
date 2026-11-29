class_name LightningStrike
extends Node3D
## Sprint 43 (D-117/118): a telegraphed lightning strike — the marker shows
## the danger zone BEFORE the bolt lands (the counter-play: walk out). At
## the detonation: a shape query damages every hurtbox inside the zone
## through the honest receive_damage path. The bolt flash is the D-035
## placeholder language; the strike despawns after it.

var strike_damage := 12.0
var strike_radius := 1.2
var strike_telegraph := 0.6
var target_mask := 0

func _ready() -> void:
	add_to_group("lightning_strikes")
	var marker := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = strike_radius
	cylinder.bottom_radius = strike_radius
	cylinder.height = 0.06
	marker.mesh = cylinder
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(1.0, 0.85, 0.2, 0.5)
	marker.material_override = material
	marker.position = Vector3(0, 0.04, 0)
	add_child(marker)
	get_tree().create_timer(strike_telegraph).timeout.connect(_detonate)

## The bolt: a shape query at the marked zone — every hurtbox inside takes
## the strike event through receive_damage (the honest path).
func _detonate() -> void:
	var space := get_world_3d().direct_space_state
	var params := PhysicsShapeQueryParameters3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = strike_radius
	params.shape = sphere
	params.transform = Transform3D(Basis(), global_position)
	params.collide_with_areas = true
	params.collide_with_bodies = false
	params.collision_mask = target_mask
	for hit in space.intersect_shape(params, 8):
		var hurtbox := hit.collider as HurtboxComponent
		if hurtbox == null:
			continue
		var bolt := DamageEvent.new()
		bolt.source = self
		bolt.amount = strike_damage
		bolt.attack_id = &"lightning_strike"
		hurtbox.receive_damage(bolt)
	_spawn_bolt()
	queue_free()

## The bolt flash: a tall white capsule from the sky, freed before the
## next swing (gameplay timing never depends on it).
func _spawn_bolt() -> void:
	var bolt := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.15
	capsule.height = 6.0
	bolt.mesh = capsule
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(1.0, 1.0, 1.0, 0.75)
	bolt.material_override = material
	bolt.position = global_position + Vector3(0, 3.0, 0)
	get_parent().add_child(bolt)
	get_tree().create_timer(0.12).timeout.connect(bolt.queue_free)
