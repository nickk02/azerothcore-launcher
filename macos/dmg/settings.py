# dmgbuild layout for AzerothCore.dmg. scripts/build-macos.sh passes `app`.
# Icon positions match the arrow drawn in background.png (660x400 points).
import os.path

app = defines["app"]
name = os.path.basename(app)

format = "UDZO"
files = [app]
symlinks = {"Applications": "/Applications"}
hide_extensions = [name]
icon = os.path.join(app, "Contents/Resources/AppIcon.icns")

background = "macos/dmg/background.png"
# The height includes the title bar.
window_rect = ((200, 200), (660, 428))
default_view = "icon-view"
icon_size = 128
text_size = 13
icon_locations = {name: (180, 190), "Applications": (480, 190)}
