with open('editor/chart_editor.gd', 'r') as f:
    lines = f.readlines()

# Find _on_detect_bpm and replace its body with a stub
new_lines = []
i = 0
while i < len(lines):
    if lines[i].strip() == 'func _on_detect_bpm() -> void:':
        new_lines.append(lines[i])  # Keep the function signature
        i += 1
        # Skip all lines until we hit the next section header
        while i < len(lines) and not lines[i].startswith('# ---'):
            i += 1
        # Add stub body
        new_lines.append('\t\tpush_warning("BPM detection not yet implemented")\n')
        new_lines.append('\n')
        # Don't increment i, let the loop handle the # --- line
        continue
    new_lines.append(lines[i])
    i += 1

with open('editor/chart_editor.gd', 'w') as f:
    f.writelines(new_lines)
print('Done')
