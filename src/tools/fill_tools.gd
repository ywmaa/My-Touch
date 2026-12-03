@tool
class_name ImageFillTools


static func fill_on_image(
	image : Image,
	result_into_mask : BitMap,
	start_pos : Vector2i,
	tolerance : float = 0.0,
	fill_contiguous : bool = true,
	selection : BitMap = null,
) -> Rect2i:
	var affected_rect : Rect2i
	result_into_mask.create(image.get_size())
	if fill_contiguous:
		affected_rect = flood_fill(image, result_into_mask, start_pos, tolerance, selection)

	else:
		affected_rect = global_fill(image, result_into_mask, start_pos, tolerance)

	return affected_rect


static func flood_fill(
	image : Image,
	result_into_mask : BitMap,
	start_pos : Vector2i,
	tolerance : float = 0.0,
	selection : BitMap = null
) -> Rect2i:
	var start_color = image.get_pixelv(start_pos)
	var affected_rect = Rect2i(start_pos, Vector2.ZERO)
	var q = [start_pos]
	while q.size() > 0:
		var x = q.pop_front()
		result_into_mask.set_bitv(x, true)
		for pos in [x + Vector2i.RIGHT, x + Vector2i.DOWN, x + Vector2i.LEFT, x + Vector2i.UP]:
			if (
				is_out_of_bounds(pos, image.get_size())
				|| result_into_mask.get_bitv(pos)
				|| (selection != null && !selection.get_bitv(pos))
			):
				continue

			if tolerance == 1.0 || get_color_distance_squared(start_color, image.get_pixelv(pos)) <= tolerance:
				affected_rect = affected_rect.expand(pos)
				result_into_mask.set_bitv(pos, true)
				q.append(pos)

	return affected_rect


static func global_fill(
	image : Image,
	result_into_mask : BitMap,
	start_pos : Vector2i,
	tolerance : float = 0.0
) -> Rect2i:
	var start_color = image.get_pixelv(start_pos)
	var affected_rect = Rect2i(start_pos, Vector2.ZERO)
	for i in image.get_width():
		for j in image.get_height():
			if tolerance == 1.0 || get_color_distance_squared(start_color, image.get_pixel(i, j)) <= tolerance:
				affected_rect = affected_rect.expand(Vector2i(i, j))
				result_into_mask.set_bit(i, j, true)

	return affected_rect


static func get_color_distance_squared(a : Color, b : Color) -> float:
	if a.a + b.a == 0.0: return 0.0
	return (
		(a.r - b.r) * (a.r - b.r)
		+ (a.g - b.g) * (a.g - b.g)
		+ (a.b - b.b) * (a.b - b.b)
		+ (a.a - b.a) * (a.a - b.a)
	) * 0.33333


static func draw_bitmap(on_node : CanvasItem, bitmap : BitMap, color : Color, offset : Vector2 = Vector2(0, 0)):
	var map_size = bitmap.get_size()
	var draw_next = false
	var rect_height = 0
	var draw_pos : Vector2
	for i in map_size.x:
		for j in map_size.y:
			if bitmap.get_bit(i, j) != draw_next || j == 0:
				if rect_height >= 1 && draw_next:
					draw_pos = Vector2(i, j - rect_height)
					if j == 0:
						draw_pos = Vector2(i - 1, map_size.y - rect_height)

					on_node.draw_rect(Rect2(
						draw_pos + offset,
						Vector2(1, rect_height)
					), color)

				rect_height = 0

			rect_height += 1
			draw_next = bitmap.get_bit(i, j)

	on_node.draw_rect(Rect2(
		offset + Vector2(map_size.x - 1, map_size.y - rect_height),
		Vector2(1, rect_height)
	), color)


static func is_out_of_bounds(pos : Vector2i, rect_size : Vector2i) -> bool:
	return (
		pos.x < 0 || pos.y < 0
		|| pos.x >= rect_size.x || pos.y >= rect_size.y
	)


## Fast fill for big images. Returns the filled pixels as an L8 image cropped to the filled
## area (white where filled), and that area in "rect". Empty image when nothing was filled.
## "tolerance" is 0..1 like fill_on_image. Pixels where both colors are transparent always match.
## "selected": one byte per pixel (the pixel selection), unselected pixels are never filled.
static func fill_mask(image : Image, start_pos : Vector2i, tolerance : float, contiguous : bool, selected := PackedByteArray()) -> Dictionary:
	var result := {"mask": Image.new(), "rect": Rect2i()}
	var w := image.get_width()
	var h := image.get_height()
	if is_out_of_bounds(start_pos, Vector2i(w, h)):
		return result
	if image.get_format() != Image.FORMAT_RGBA8:
		image = image.duplicate()
		image.convert(Image.FORMAT_RGBA8)
	var pixels : PackedInt32Array = image.get_data().to_int32_array()
	var start : int = pixels[start_pos.y * w + start_pos.x]
	var use_selection := selected.size() == w * h
	if use_selection and selected[start_pos.y * w + start_pos.x] == 0:
		return result # Outside the selection
	# Same distance as get_color_distance_squared, in 0..255 channel units
	var max_distance : int = int(tolerance * 3.0 * 255.0 * 255.0)
	var sr : int = start & 0xFF
	var sg : int = (start >> 8) & 0xFF
	var sb : int = (start >> 16) & 0xFF
	var sa : int = (start >> 24) & 0xFF
	var exact := tolerance <= 0.0
	# Only colors seen so far are measured, drawings have few distinct colors
	var matches_cache := {}
	var mask := PackedByteArray()
	mask.resize(w * h)
	var min_x := w
	var min_y := h
	var max_x := -1
	var max_y := -1

	if !contiguous:
		for i in w * h:
			var c : int = pixels[i]
			var hit : bool
			if c == start: hit = true
			elif exact: hit = false
			elif matches_cache.has(c): hit = matches_cache[c]
			else:
				hit = _color_matches(c, sr, sg, sb, sa, max_distance)
				matches_cache[c] = hit
			if hit and use_selection and selected[i] == 0:
				hit = false
			if hit:
				mask[i] = 255
				var x := i % w
				@warning_ignore("integer_division")
				var y := i / w
				min_x = mini(min_x, x); max_x = maxi(max_x, x)
				min_y = mini(min_y, y); max_y = maxi(max_y, y)
	else:
		# Scanline flood fill: fill whole horizontal runs, seed the rows above and below
		var stack := PackedInt32Array([start_pos.y * w + start_pos.x])
		while !stack.is_empty():
			var seed_index : int = stack[stack.size() - 1]
			stack.resize(stack.size() - 1)
			if mask[seed_index] != 0:
				continue
			@warning_ignore("integer_division")
			var y : int = seed_index / w
			var row : int = y * w
			var left : int = seed_index - row
			var right : int = left
			while left > 0:
				var c : int = pixels[row + left - 1]
				if mask[row + left - 1] != 0: break
				if use_selection and selected[row + left - 1] == 0: break
				if c != start:
					if exact: break
					if !matches_cache.has(c): matches_cache[c] = _color_matches(c, sr, sg, sb, sa, max_distance)
					if !matches_cache[c]: break
				left -= 1
			while right < w - 1:
				var c : int = pixels[row + right + 1]
				if mask[row + right + 1] != 0: break
				if use_selection and selected[row + right + 1] == 0: break
				if c != start:
					if exact: break
					if !matches_cache.has(c): matches_cache[c] = _color_matches(c, sr, sg, sb, sa, max_distance)
					if !matches_cache[c]: break
				right += 1
			for x in range(left, right + 1):
				mask[row + x] = 255
			min_x = mini(min_x, left); max_x = maxi(max_x, right)
			min_y = mini(min_y, y); max_y = maxi(max_y, y)
			for ny in [y - 1, y + 1]:
				if ny < 0 or ny >= h:
					continue
				var nrow : int = ny * w
				var in_run := false
				for x in range(left, right + 1):
					var i : int = nrow + x
					var hit : bool = false
					if mask[i] == 0 and (!use_selection or selected[i] != 0):
						var c : int = pixels[i]
						if c == start: hit = true
						elif !exact:
							if !matches_cache.has(c): matches_cache[c] = _color_matches(c, sr, sg, sb, sa, max_distance)
							hit = matches_cache[c]
					if hit and !in_run:
						stack.append(i)
					in_run = hit

	if max_x < 0:
		return result
	var rect := Rect2i(min_x, min_y, max_x - min_x + 1, max_y - min_y + 1)
	var full := Image.create_from_data(w, h, false, Image.FORMAT_L8, mask)
	result.mask = full.get_region(rect)
	result.rect = rect
	return result


static func _color_matches(c : int, sr : int, sg : int, sb : int, sa : int, max_distance : int) -> bool:
	var a : int = (c >> 24) & 0xFF
	if a == 0 and sa == 0:
		return true
	var dr : int = (c & 0xFF) - sr
	var dg : int = ((c >> 8) & 0xFF) - sg
	var db : int = ((c >> 16) & 0xFF) - sb
	var da : int = a - sa
	return dr * dr + dg * dg + db * db + da * da <= max_distance
