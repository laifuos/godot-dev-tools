@tool
extends EditorPlugin
## Godot 游戏开发工具 — editor utilities for indie developers.
##
## Tools (Project > Tools menu):
## - 清理空节点: recursively remove plain Node children with no children/scripts
## - 检查失效信号连接: report signal connections pointing at missing methods
## - 节点网格对齐: snap selected Node2D/Control positions to a 16px grid
## - 节点等距分布: spread selected Node2D/Control evenly along X or Y
## - 批量重命名选中节点: add a prefix and/or suffix to selected nodes
## - 查找资源引用: scan res:// scenes/resources for references to a path
##
## Destructive edits go through the editor undo history, so Ctrl+Z works.

const GRID_SIZE := 16.0
const MENU_ITEMS: Array[String] = [
	"Dev Tools: 清理空节点",
	"Dev Tools: 检查失效信号连接",
	"Dev Tools: 节点网格对齐",
	"Dev Tools: 节点水平等距分布",
	"Dev Tools: 节点垂直等距分布",
	"Dev Tools: 批量重命名选中节点…",
	"Dev Tools: 查找资源引用…",
]

var _rename_dialog: ConfirmationDialog
var _prefix_edit: LineEdit
var _suffix_edit: LineEdit
var _ref_dialog: ConfirmationDialog
var _ref_edit: LineEdit


func _enter_tree() -> void:
	add_tool_menu_item(MENU_ITEMS[0], _clean_empty_nodes)
	add_tool_menu_item(MENU_ITEMS[1], _check_signal_connections)
	add_tool_menu_item(MENU_ITEMS[2], _align_to_grid)
	add_tool_menu_item(MENU_ITEMS[3], _distribute_horizontal)
	add_tool_menu_item(MENU_ITEMS[4], _distribute_vertical)
	add_tool_menu_item(MENU_ITEMS[5], _show_rename_dialog)
	add_tool_menu_item(MENU_ITEMS[6], _show_reference_dialog)
	_build_dialogs()


func _exit_tree() -> void:
	for item in MENU_ITEMS:
		remove_tool_menu_item(item)
	if is_instance_valid(_rename_dialog):
		_rename_dialog.queue_free()
	if is_instance_valid(_ref_dialog):
		_ref_dialog.queue_free()


# ---------------------------------------------------------------- scene cleanup

func _clean_empty_nodes() -> void:
	var root := get_editor_interface().get_edited_scene_root()
	if root == null:
		push_warning("Dev Tools: 没有打开的场景")
		return
	var targets: Array[Node] = []
	_collect_empty_nodes(root, root, targets)
	if targets.is_empty():
		print("Dev Tools: 没有发现空节点")
		return
	var undo := get_undo_redo()
	undo.create_action("Dev Tools: 清理空节点")
	for node in targets:
		undo.add_do_method(node.get_parent(), "remove_child", node)
		undo.add_undo_method(node.get_parent(), "add_child", node)
		undo.add_undo_method(node, "set_owner", root)
		undo.add_undo_reference(node)
	undo.commit_action()
	print("Dev Tools: 已移除 %d 个空节点（可 Ctrl+Z 撤销）" % targets.size())


func _collect_empty_nodes(node: Node, root: Node, out: Array[Node]) -> void:
	for child in node.get_children():
		_collect_empty_nodes(child, root, out)
		# Only plain, scriptless, childless Nodes that belong to this scene.
		if child == root or child.get_child_count() > 0:
			continue
		if child.get_class() != "Node" or child.get_script() != null:
			continue
		if child.owner != root and child.owner != null:
			continue  # inside an instanced scene, leave it alone
		out.append(child)


func _check_signal_connections() -> void:
	var root := get_editor_interface().get_edited_scene_root()
	if root == null:
		push_warning("Dev Tools: 没有打开的场景")
		return
	var problems := 0
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		stack.append_array(node.get_children())
		for sig in node.get_signal_list():
			for conn in node.get_signal_connection_list(sig.name):
				var target: Object = conn.callable.get_object()
				var method: StringName = conn.callable.get_method()
				if target == null or not target.has_method(method):
					problems += 1
					push_warning("Dev Tools: 失效连接 %s.%s -> %s" % [
						root.get_path_to(node), sig.name, method])
	if problems == 0:
		print("Dev Tools: 信号连接检查通过，没有失效连接")
	else:
		print("Dev Tools: 发现 %d 个失效信号连接，详见警告" % problems)


# ---------------------------------------------------------------- layout

func _selected_positioned() -> Array[Node]:
	var result: Array[Node] = []
	for node in get_editor_interface().get_selection().get_selected_nodes():
		if node is Node2D or node is Control:
			result.append(node)
	return result


func _align_to_grid() -> void:
	var nodes := _selected_positioned()
	if nodes.is_empty():
		push_warning("Dev Tools: 先选中要对齐的 Node2D / Control 节点")
		return
	var undo := get_undo_redo()
	undo.create_action("Dev Tools: 节点网格对齐")
	for node in nodes:
		var snapped: Vector2 = node.position.snapped(Vector2(GRID_SIZE, GRID_SIZE))
		undo.add_do_property(node, "position", snapped)
		undo.add_undo_property(node, "position", node.position)
	undo.commit_action()
	print("Dev Tools: 已对齐 %d 个节点到 %dpx 网格" % [nodes.size(), int(GRID_SIZE)])


func _distribute_horizontal() -> void:
	_distribute(true)


func _distribute_vertical() -> void:
	_distribute(false)


func _distribute(horizontal: bool) -> void:
	var nodes := _selected_positioned()
	if nodes.size() < 3:
		push_warning("Dev Tools: 等距分布至少选中 3 个 Node2D / Control 节点")
		return
	if horizontal:
		nodes.sort_custom(func(a: Node, b: Node) -> bool: return a.position.x < b.position.x)
	else:
		nodes.sort_custom(func(a: Node, b: Node) -> bool: return a.position.y < b.position.y)
	var first: float = nodes[0].position.x if horizontal else nodes[0].position.y
	var last: float = nodes[-1].position.x if horizontal else nodes[-1].position.y
	var step := (last - first) / float(nodes.size() - 1)
	var undo := get_undo_redo()
	undo.create_action("Dev Tools: 节点等距分布")
	for i in nodes.size():
		var pos: Vector2 = nodes[i].position
		var moved := Vector2(first + step * i, pos.y) if horizontal \
			else Vector2(pos.x, first + step * i)
		undo.add_do_property(nodes[i], "position", moved)
		undo.add_undo_property(nodes[i], "position", pos)
	undo.commit_action()
	print("Dev Tools: 已等距分布 %d 个节点" % nodes.size())


# ---------------------------------------------------------------- rename

func _build_dialogs() -> void:
	_rename_dialog = ConfirmationDialog.new()
	_rename_dialog.title = "批量重命名选中节点"
	var rename_box := VBoxContainer.new()
	_prefix_edit = LineEdit.new()
	_prefix_edit.placeholder_text = "前缀（可空），例如 Enemy_"
	_suffix_edit = LineEdit.new()
	_suffix_edit.placeholder_text = "后缀（可空），例如 _v2"
	rename_box.add_child(_prefix_edit)
	rename_box.add_child(_suffix_edit)
	_rename_dialog.add_child(rename_box)
	_rename_dialog.confirmed.connect(_apply_rename)
	get_editor_interface().get_base_control().add_child(_rename_dialog)

	_ref_dialog = ConfirmationDialog.new()
	_ref_dialog.title = "查找资源引用"
	_ref_edit = LineEdit.new()
	_ref_edit.placeholder_text = "资源路径，例如 res://scripts/player.gd"
	_ref_dialog.add_child(_ref_edit)
	_ref_dialog.confirmed.connect(_apply_reference_search)
	get_editor_interface().get_base_control().add_child(_ref_dialog)


func _show_rename_dialog() -> void:
	_rename_dialog.popup_centered(Vector2i(360, 140))


func _apply_rename() -> void:
	var prefix := _prefix_edit.text.strip_edges()
	var suffix := _suffix_edit.text.strip_edges()
	if prefix.is_empty() and suffix.is_empty():
		push_warning("Dev Tools: 前缀和后缀至少填一个")
		return
	var selected := get_editor_interface().get_selection().get_selected_nodes()
	if selected.is_empty():
		push_warning("Dev Tools: 先选中要重命名的节点")
		return
	var undo := get_undo_redo()
	undo.create_action("Dev Tools: 批量重命名")
	for node in selected:
		undo.add_do_property(node, "name", prefix + String(node.name) + suffix)
		undo.add_undo_property(node, "name", node.name)
	undo.commit_action()
	print("Dev Tools: 已重命名 %d 个节点" % selected.size())


# ---------------------------------------------------------------- references

func _show_reference_dialog() -> void:
	var paths := get_editor_interface().get_selected_paths()
	if not paths.is_empty():
		_ref_edit.text = paths[0]
	_ref_dialog.popup_centered(Vector2i(420, 110))


func _apply_reference_search() -> void:
	var needle := _ref_edit.text.strip_edges()
	if needle.is_empty():
		push_warning("Dev Tools: 输入要查找的资源路径")
		return
	var hits: Array[String] = []
	_scan_dir("res://", needle, hits)
	if hits.is_empty():
		print("Dev Tools: 没有场景/资源引用 %s" % needle)
	else:
		print("Dev Tools: %s 被 %d 个文件引用：" % [needle, hits.size()])
		for hit in hits:
			print("  ", hit)


func _scan_dir(path: String, needle: String, hits: Array[String]) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not entry.begins_with("."):
			var full := path.path_join(entry)
			if dir.current_is_dir():
				if entry != ".godot":
					_scan_dir(full, needle, hits)
			elif entry.get_extension() in ["tscn", "tres", "gd", "cfg", "godot"]:
				var text := FileAccess.get_file_as_string(full)
				if text.contains(needle):
					hits.append(full)
		entry = dir.get_next()
	dir.list_dir_end()
