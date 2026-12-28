# Réglages de dmgbuild : petite fenêtre, Whispr à gauche, Applications à droite.
# Pas d'image de fond : le Finder garde ainsi des noms lisibles en mode clair comme en mode sombre.
app = defines["app"]
format = "UDZO"
files = [app]
symlinks = {"Applications": "/Applications"}
window_rect = ((400, 300), (520, 300))
default_view = "icon-view"
show_toolbar = show_status_bar = show_tab_view = show_pathbar = show_sidebar = False
icon_size = 128
text_size = 13
icon_locations = {"Whispr.app": (150, 122), "Applications": (370, 122)}
