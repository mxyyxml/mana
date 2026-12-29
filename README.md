# mana

Endless highway traffic game in the style of No Hesi. Pass traffic as close and as fast as you can; touch a car and the run is over.

Open the folder in [Godot 4.5](https://godotengine.org/download) or later and press F5.

Drive with WASD, arrows or a gamepad's left stick. Enter, Space or gamepad A restarts after a crash.

## Multiplayer

One player presses Host; the others type that player's IP address and press Join (up to 32 players). On the same Wi-Fi it works as is. Over the internet the host must forward UDP port 7777 on their router, or everyone can join a VPN such as Tailscale. Players see the same traffic and drive through each other.

## Radio

Open the Spotify desktop app, then press M to play or pause and N for the next track. The game only sends play and next commands to the app: Spotify's developer policy does not allow games to use its API.

## Browser version

`web/build.sh <godot binary> <output folder>` builds it, once Godot's web export templates are installed. It runs on any static host. It has no multiplayer or radio: browsers cannot use the network connections they need.

On a touch screen the car accelerates by itself: hold the left or right half to steer, both to brake.

## Graphics

The desktop game uses Godot's Forward+ renderer. Browsers get the Compatibility renderer, where baked shading, backlit needles and haze stand in for ambient occlusion, subsurface scattering and volumetric light. If the frame rate stays under 45 the game lowers its own quality.

`world.gdshaderinc` holds the shape of the road and hills for every shader. Its constants are mirrored at the top of `main.gd`; change both.

## Changing things

The numbers that set the feel (speed, grip, traffic, scoring) are at the top of `main.gd`.

Tests: `godot --headless --script test.gd`
