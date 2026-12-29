# Saves

One pattern for every platform. **When** to write differs: on Windows when the player saves, at meaningful moments and on closing (`desktop.md`), on Android at meaningful moments and each time the app goes to the background (`mobile.md`), because nothing tells it that it is being ended.

Write to a temporary file, then rename, so a kill halfway leaves the old save intact:

```gdscript
const SAVE_PATH := "user://save.json"

func save_game(data: Dictionary) -> bool:
	var tmp := SAVE_PATH + ".tmp"
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		return false
	var ok := file.store_string(JSON.stringify(data))
	file.close()
	return ok and DirAccess.rename_absolute(tmp, SAVE_PATH) == OK
```

- Put a `version` number in from the first release, migrate one version at a time, and keep a copy of the old file before migrating.
- On load, treat missing, corrupt and out-of-range data as normal: check types, clamp, fall back to defaults, and never crash. Keep an unreadable file
  under another name; don't overwrite it.
- JSON turns integers into floats and can't hold `Vector2`. Convert explicitly. Integers above 2^53 lose precision.
- `user://` is another folder on each platform, so a save stays on its device unless the game moves it. Write nothing into it that only holds there, such as a path, a window size or a key binding.
