# Contact sheet of a frame sequence (verification): 4 columns, each frame scaled
# to 640 px wide, frame time in the file name kept in order.
#   godot --headless --path game -s res://dev/basic_warrior_demo/bw_contact_sheet.gd -- --dir=<abs> --out=<abs png> [--from=0] [--count=20]
extends SceneTree


func _init() -> void:
	var a := {}
	for s in OS.get_cmdline_user_args():
		if "=" in s:
			a[s.substr(2).get_slice("=", 0)] = s.get_slice("=", 1)
	var files := Array(DirAccess.get_files_at(a["dir"])).filter(func(f): return f.ends_with(".png"))
	files.sort()
	files = files.slice(int(a.get("from", "0")), int(a.get("from", "0")) + int(a.get("count", "20")))
	var w := 640
	var tiles: Array = []
	for f in files:
		var im := Image.load_from_file(a["dir"] + "/" + f)
		im.resize(w, int(im.get_height() * w / float(im.get_width())))
		tiles.append(im)
	var h: int = tiles[0].get_height()
	var cols := 4
	var rows := int(ceil(tiles.size() / float(cols)))
	var sheet := Image.create(w * cols, h * rows, false, Image.FORMAT_RGBA8)
	for i in tiles.size():
		var t: Image = tiles[i]
		t.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(t, Rect2i(0, 0, w, h), Vector2i((i % cols) * w, (i / cols) * h))
	sheet.save_png(a["out"])
	print("sheet %d frames -> %s" % [tiles.size(), a["out"]])
	quit(0)
