# mana

Endless highway traffic game in the style of No Hesi. Cut between the cars as close and as fast as you can; touch one and the run is over.

Open the folder in [Godot 4.5](https://godotengine.org/download) or later and press F5.

Drive with WASD, arrows or a gamepad's left stick. Enter, Space or gamepad A restarts after a crash. Esc opens the menu.

## Scoring

A pass pays 100 points within 1.2 m, 200 within 0.5 m and 300 within 0.2 m, times a speed bonus (up to x3.2) and your combo (up to x20). Threading between two cars pays double. The combo runs out if you stop passing, faster the higher it is, and scraping a barrier loses it. The shoulder pays nothing, and broken-down cars wait there. Best scores are saved and unlock paint colours.

## Multiplayer

In the menu, one player presses Host; the others type that player's IP address and press Join (up to 32 players). On the same Wi-Fi it works as is. Over the internet the host must forward UDP port 7777 on their router, or everyone can join a VPN such as Tailscale. Players see the same traffic and drive through each other.

## Radio

Open the Spotify desktop app, then press M to play or pause and N for the next track. The game only sends play and next commands to the app: Spotify's developer policy does not allow games to use its API.

## Browser version

`web/build.sh <godot binary> <output folder>` builds it, once Godot's web export templates are installed. It runs on any static host. It has no multiplayer or radio: browsers cannot use the network connections they need.

On a touch screen the car accelerates by itself: slide a thumb to steer, add a second finger to brake.

## Graphics

The desktop game uses Godot's Forward+ renderer. Browsers get the Compatibility renderer, where baked shading, backlit needles and haze stand in for ambient occlusion, subsurface scattering and volumetric light. If the frame rate stays under 45 the game lowers its own quality.

`world.gdshaderinc` holds the shape of the road and hills for every shader. Its constants are mirrored at the top of `main.gd`; change both.

## Changing things

The numbers that set the feel (speed, steering, scoring) are at the top of `main.gd`, and traffic is at the top of `traffic.gd`. Every sound is made in `sound.gd`; there are no recordings.

Tests: `godot --headless --script test.gd`

Lettering is Barlow Condensed, under the SIL Open Font License (`fonts/OFL.txt`).
