extends RefCounted

## Bodies drawn by game.gd's real-world RemotePlayer warm (`_warm_remote_bodies`).
##
## A network guest builds one RemotePlayer per roster entry in its first frames.
## Its first draw links the body, gear, name tag, HP bar and shadow programs; on
## web Compatibility a link costs seconds, which is what froze the guest's first
## seconds of a fight. Each entry here is drawn once (hidden) before those bodies
## exist.
##
## skin 0 = the class body of that team: on team 1 that is the class's free Dark
## default (minion 5 / skeleton mage 7 / skeleton rogue 6). `weapon` / `shield`
## are the catalogue meshes hero.gd SKIN_FALLBACK_GEAR attaches when a rig ships
## no matching gear node (203 bow, 205/305 blade + large shield, 206/307 axe +
## small shield, 207 staff, 208 crossbow). Ordering matters: the most likely
## bodies come first, so a device that hits the warm budget still has them hot.
##
## Kept out of game.gd so tools/bot_skin_warmup_check.gd can validate the list
## without compiling game.gd (and its autoload references) in a bare SceneTree.

const BODIES := [
	{"cls": 0, "team": 1, "skin": 5, "weapon": 206, "shield": 307},  # Dark minion
	{"cls": 2, "team": 1, "skin": 6, "weapon": 208, "shield": 0},    # Dark rogue
	{"cls": 1, "team": 1, "skin": 7, "weapon": 207, "shield": 0},    # Dark skeleton mage
	{"cls": 0, "team": 1, "skin": 4, "weapon": 205, "shield": 305},  # Skeleton-Warrior
	{"cls": 0, "team": 0, "skin": 0, "weapon": 0, "shield": 0},      # Light warrior
	{"cls": 1, "team": 0, "skin": 0, "weapon": 0, "shield": 0},      # Light mage
	{"cls": 2, "team": 0, "skin": 0, "weapon": 0, "shield": 0},      # Light archer
	{"cls": 2, "team": 0, "skin": 3, "weapon": 203, "shield": 0},    # Ranger bow
	{"cls": 0, "team": 0, "skin": 1, "weapon": 0, "shield": 0},      # Barbarian
	{"cls": 2, "team": 0, "skin": 2, "weapon": 0, "shield": 0},      # Huntress
]
