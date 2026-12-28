# Réglages de dmgbuild : petite fenêtre, Whispr à gauche, Applications à droite.
app = defines["app"]
format = "UDZO"
files = [app]
symlinks = {"Applications": "/Applications"}
background = "dmg/fond.png"  # fond@2x.png est pris tout seul pour les écrans Retina
window_rect = ((300, 300), (640, 440))
default_view = "icon-view"
show_toolbar = show_status_bar = show_tab_view = show_pathbar = show_sidebar = False
icon_size = 112
text_size = 13
icon_locations = {"Whispr.app": (170, 170), "Applications": (470, 170)}
