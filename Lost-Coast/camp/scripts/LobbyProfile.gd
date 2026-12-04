extends RefCounted

const PATH := "user://camp_profile.json"
const OPTIONS := {"head": ["Livre", "Chapéu", "Capuz"], "pack": ["Sem mochila", "Mochila"], "tool": ["Lanterna", "Machado"]}
const DEFAULTS := {"head": 1, "pack": 1, "tool": 0, "breathing": true}

# IDs são números estáveis. Um campo antigo ou inválido só afeta aquela escolha.
static func read() -> Dictionary:
	var result := DEFAULTS.duplicate()
	if not FileAccess.file_exists(PATH):
		return result
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if typeof(data) != TYPE_DICTIONARY:
		return result
	for key: String in OPTIONS:
		var entry: Variant = data.get(key)
		if typeof(entry) in [TYPE_INT, TYPE_FLOAT] and entry == floor(entry) and entry >= 0 and entry < OPTIONS[key].size():
			result[key] = int(entry)
	if typeof(data.get("breathing")) == TYPE_BOOL:
		result.breathing = data.breathing
	return result

static func write(data: Dictionary) -> Error:
	# Só substitui a versão anterior depois de gravar o arquivo temporário.
	var file := FileAccess.open(PATH + ".tmp", FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(data))
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK:
		return error
	return DirAccess.rename_absolute(PATH + ".tmp", PATH)
