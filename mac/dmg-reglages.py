# Mise en page de l'image disque Flocon, lue par dmgbuild (voir package.sh).
# dmgbuild écrit lui-même le fichier .DS_Store : pas besoin de piloter le Finder.
import os.path
stage = defines["stage"]
format = "UDZO"
filesystem = "HFS+"
files = [os.path.join(stage, "Flocon.app"), os.path.join(stage, "LISEZ-MOI.txt"), os.path.join(stage, "README.txt")]
symlinks = {"Applications": "/Applications"}
icon = "AppIcon.icns"                 # icône du disque monté
background = "dmg-fond.tiff"          # 640 × 400, avec sa version Retina
window_rect = ((200, 120), (640, 400))
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
default_view = "icon-view"
arrange_by = None
icon_size = 96
text_size = 13
icon_locations = {"Flocon.app": (160, 205), "Applications": (480, 205), "README.txt": (250, 330), "LISEZ-MOI.txt": (390, 330)}
