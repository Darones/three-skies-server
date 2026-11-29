extends RefCounted

## Central feature flags: one source of truth, no scattered `false`.
##
## Access through preload, there is no class_name on purpose (same pattern as
## support_links.gd):
##   const FEATURE_FLAGS := preload("res://scripts/feature_flags.gd")
##
## DAILY_QUESTS_UI_ENABLED = false hides every daily-quests surface while the
## VK/OK moderation is pending:
##   * lobby: inline table "DailyQuestsTable", desktop/mobile overlay
##     "DailyQuestsOverlay", the mobile inventory button "ЗАДАНИЯ" and its X/3
##     badge; the lobby also stops asking the server for /quests;
##   * battle pause: the "Задания дня" button and the read-only panel, and the
##     menu goes back from 420x404 to the 420x360 it had before that button.
##
## The server, the /quests data, the quests panel script and the probes stay
## intact: flip this one constant to true to bring the whole feature back.

const DAILY_QUESTS_UI_ENABLED := false
