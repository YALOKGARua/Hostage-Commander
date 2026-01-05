if ContourExt and ContourExt._types and not ContourExt._types.hc_role then
	ContourExt._types.hc_role = {
		priority = 2,
		unique = true,
		material_swap_required = true,
		color = tweak_data and tweak_data.contour and tweak_data.contour.character and tweak_data.contour.character.friendly_color or Vector3(0.2, 0.7, 1)
	}
end

if ContourExt and ContourExt._types and not ContourExt._types.hc_target then
	ContourExt._types.hc_target = {
		priority = 1,
		unique = true,
		material_swap_required = true,
		color = tweak_data and tweak_data.contour and tweak_data.contour.character and tweak_data.contour.character.downed_color or Vector3(1, 0.5, 0)
	}
end