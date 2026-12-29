extends Node
## Car radio: remote-controls the Spotify desktop app running on this computer.


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_pressed() and not event.is_echo():
		match event.physical_keycode:
			KEY_M: send("PlayPause", "playpause", 179)
			KEY_N: send("Next", "next track", 176)


func send(mpris: String, applescript: String, media_key: int) -> void:
	match OS.get_name():
		"Windows":
			# shortcut: the media key goes to whichever player was used last, not always Spotify
			OS.create_process("powershell", ["-NoProfile", "-Command",
				"(New-Object -ComObject WScript.Shell).SendKeys([char]%d)" % media_key])
		"macOS":
			OS.create_process("osascript", ["-e", "tell application \"Spotify\" to " + applescript])
		"Linux":
			OS.create_process("dbus-send", ["--type=method_call", "--dest=org.mpris.MediaPlayer2.spotify", "/org/mpris/MediaPlayer2",
				"org.mpris.MediaPlayer2.Player." + mpris])
