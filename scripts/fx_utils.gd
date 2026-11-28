class_name FxUtils
extends RefCounted

const SOFT_GROUND_GLOW_SHADER: Shader = preload("res://shaders/soft_ground_glow.gdshader")
const BLESSING_RUNE_TEXTURE: Texture2D = preload("res://ui/fx/blessing_rune.png")

## One shared material for every Golden Blessing rune (HeroUnit and the
## RemotePlayer puppets used to build their own copy on the first cast). The
## material never changes after creation, so one instance is enough and the
## first blessing no longer allocates / links a material in the fight.
static var _blessing_rune_material: StandardMaterial3D = null


static func blessing_rune_material() -> StandardMaterial3D:
	if _blessing_rune_material == null:
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		material.no_depth_test = false
		material.render_priority = 2
		material.albedo_texture = BLESSING_RUNE_TEXTURE
		material.albedo_color = Color(1.0, 0.88, 0.48, 0.9)
		material.emission_enabled = true
		material.emission = Color(1.0, 0.68, 0.18)
		material.emission_energy_multiplier = 1.5
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_blessing_rune_material = material
	return _blessing_rune_material


static func blessing_rune(size: float = 2.8) -> MeshInstance3D:
	var rune := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	rune.mesh = quad
	rune.material_override = blessing_rune_material()
	rune.rotation_degrees.x = -90.0
	rune.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return rune


static func soft_ground_glow(size: float, color: Color, ring_bias := 0.0, intensity := 0.8, inner_fade := 0.0) -> MeshInstance3D:
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE
	var instance := MeshInstance3D.new()
	instance.mesh = plane
	instance.scale = Vector3(size, 1.0, size)
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = SOFT_GROUND_GLOW_SHADER
	material.set_shader_parameter("glow_color", color)
	material.set_shader_parameter("intensity", intensity)
	material.set_shader_parameter("ring_bias", ring_bias)
	material.set_shader_parameter("inner_fade", inner_fade)
	instance.material_override = material
	return instance


static func set_glow_color(instance: MeshInstance3D, color: Color) -> void:
	var material := instance.material_override as ShaderMaterial
	if material != null:
		material.set_shader_parameter("glow_color", color)


static func set_glow_intensity(instance: MeshInstance3D, value: float) -> void:
	var material := instance.material_override as ShaderMaterial
	if material != null:
		material.set_shader_parameter("intensity", value)
