@tool
extends EditorPlugin
## Godot 游戏开发工具 — editor utilities entry point.

func _enter_tree() -> void:
	add_tool_menu_item("Dev Tools: 清理空节点", _clean_empty_nodes)
	add_tool_menu_item("Dev Tools: 节点网格对齐", _align_to_grid)

func _exit_tree() -> void:
	remove_tool_menu_item("Dev Tools: 清理空节点")
	remove_tool_menu_item("Dev Tools: 节点网格对齐")

func _clean_empty_nodes() -> void:
	var root := get_editor_interface().get_edited_scene_root()
	if root == null:
		return
	var removed := 0
	for node in root.get_children():
		if node.get_child_count() == 0 and node.get_class() == "Node":
			node.queue_free()
			removed += 1
	print("Dev Tools: removed %d empty nodes" % removed)

func _align_to_grid(grid: float = 16.0) -> void:
	var selection := get_editor_interface().get_selection()
	for node in selection.get_selected_nodes():
		if node is Node2D:
			node.position = node.position.snapped(Vector2(grid, grid))
