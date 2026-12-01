extends Node

## Results-screen ad flow. All real ad work goes through PlatformBridge (store
## providers) or the legacy Platform adapter; the core never waits on a fake
## timer and never grants a reward without a completed adapter callback.

signal rewarded_ad_completed

const MIN_MATCHES_FOR_ADS := 3
const NOVICE_INTERSTITIAL_COOLDOWN := 30 * 60
# Platform rule (Pikabu, and the other stores we publish to): two interstitials
# must be at least two minutes apart. Shorter is a moderation finding, not a
# preference, so the gate lives here and every interstitial path obeys it.
const INTERSTITIAL_COOLDOWN_SEC := 120
# One overlay reason for the whole ad surface: the focus guard counts reasons,
# so every exit path releases exactly what it took.
const AD_OVERLAY_REASON := "ad"
# The bridge answers with a signal. A provider that never settles must not
# leave the results screen waiting, so the wait is bounded and a timeout reads
# exactly like a closed adapter.
const BRIDGE_AD_TIMEOUT_MS := 180000

var ad_showing := false
# Store counters: `gameStarted` is sent once per launch, from the first idle
# frame after the entry screen exists.
var game_started_notified := false
var game_started_calls := 0
var rewarded_watched_this_results := false
# Set as soon as a rewarded ad is requested, before the adapter answers. A
# failed or timed-out rewarded still means the player already sat through one
# ad screen: the results screen must not show an interstitial on top of it.
var rewarded_attempted_this_results := false
var interstitial_shown_this_results := false
# The x2 button is an ad offer even when the player never taps it. Tracked once
# per results screen so the dashboard can show watched / not watched.
var rewarded_offer_tracked := false
# Local, monotonic stamp of the last interstitial screen. The server copy
# (`MetaProgression.last_interstitial_at`) is in whole seconds and only arrives
# after a round trip, so this one keeps the two closest screens 120 s apart even
# before the profile answers, and survives a lost server write.
var _last_interstitial_msec := 0


func _ready() -> void:
	# The ad screens are awaited across a paused tree (the overlay guard pauses
	# the game while a store ad is on screen), so this node must keep running.
	process_mode = Node.PROCESS_MODE_ALWAYS
	# The launcher counts the play only once a screen is actually up, so this
	# runs deferred (first idle frame) instead of during autoload setup.
	call_deferred("notify_game_started_once")


## Sends `gameStarted` to the store exactly once per launch. Idempotent: an
## entry scene may call it too, and a second entry splash changes nothing.
func notify_game_started_once() -> void:
	if game_started_notified:
		return
	game_started_notified = true
	game_started_calls += 1
	PlatformBridge.notify_game_started()
	print("[Ads] game started reported (platform=%s)" % PlatformBridge.platform_name())


## True when a real store provider answers through the bridge. Stage 1 runs
## BridgeNone on every platform, so NONE and the local provider keep the legacy
## Platform adapter branches: an SDK that exists today keeps working.
func _bridge_ads_active() -> bool:
	if PlatformBridge == null:
		return false
	if PlatformBridge.platform == PlatformBridge.Platform.NONE:
		return false
	return PlatformBridge.provider_name() != "bridge_none"


## The provider behind the bridge, read through the autoload without changing
## it. Providers are RefCounted, so their script API is the only contract:
## `can_show` is probed by name and a provider without it falls back below.
func _bridge_provider() -> RefCounted:
	if PlatformBridge == null:
		return null
	var found: Variant = PlatformBridge.get("_provider")
	if found is RefCounted:
		return found
	return null


## Whether the bridge can serve an ad right now, plus a short reason for the
## results log. The provider's own `can_show(rewarded)` answer wins when it
## has one. Fallback: a Pikabu page needs the SDK handshake (`is_ready`),
## which a player who finished a match has had for minutes; the other store
## providers are trusted the same way their legacy adapters were.
func _bridge_ad_availability(rewarded: bool) -> Dictionary:
	var provider := _bridge_provider()
	if provider != null and provider.has_method("can_show"):
		var answer: Variant = provider.call("can_show", rewarded)
		if answer is bool:
			return {"available": bool(answer), "reason": "provider_can_show" if bool(answer) else "provider_cannot_show"}
	if PlatformBridge.platform == PlatformBridge.Platform.PIKABU:
		var ready := PlatformBridge.is_ready()
		return {"available": ready, "reason": "pikabu_sdk_ready" if ready else "pikabu_sdk_not_ready"}
	return {"available": true, "reason": "bridge_provider"}


func _interstitial_available() -> bool:
	if _bridge_ads_active():
		# A "no" from the provider counts as a failed ad, the same as a
		# no-fill from a store SDK.
		return bool(_bridge_ad_availability(false)["available"])
	return Platform.is_interstitial_available()


func _rewarded_available() -> bool:
	if _bridge_ads_active():
		return bool(_bridge_ad_availability(true)["available"])
	return Platform.is_rewarded_available()


## The x2 offer as one decision the results screen can log: the same
## bridge-first rule `show_rewarded_ad` follows when the button is pressed,
## so the offer never promises an ad the flow cannot run.
func rewarded_availability() -> Dictionary:
	if not _bridge_ads_active():
		if Platform.is_rewarded_available():
			return {"available": true, "reason": "legacy_adapter"}
		return {"available": false, "reason": "legacy_unavailable"}
	return _bridge_ad_availability(true)


## Plain availability answer for callers that only need the boolean.
func rewarded_available() -> bool:
	return _rewarded_available()


## Seconds still left before another interstitial is allowed; 0 means "now".
## Both clocks are checked: the local monotonic one covers the same launch and a
## lagging profile, the server one covers a restart and a second device.
func interstitial_cooldown_left() -> float:
	var left := 0.0
	if _last_interstitial_msec > 0:
		var local_elapsed_ms := Time.get_ticks_msec() - _last_interstitial_msec
		left = maxf(left, float(INTERSTITIAL_COOLDOWN_SEC) - float(local_elapsed_ms) / 1000.0)
	if MetaProgression.last_interstitial_at > 0:
		var server_elapsed := Time.get_unix_time_from_system() - float(MetaProgression.last_interstitial_at)
		left = maxf(left, float(INTERSTITIAL_COOLDOWN_SEC) - server_elapsed)
	return maxf(left, 0.0)


func interstitial_on_cooldown() -> bool:
	return interstitial_cooldown_left() > 0.0


## One ad through the bridge: connects `ad_finished`, asks for the ad and waits
## for that single signal. Never blocks the frame, and a missing answer becomes
## `false` instead of a stuck results screen.
func _bridge_show_ad(rewarded: bool) -> bool:
	if not _bridge_ads_active():
		return false
	var answer := {"done": false, "rewarded": false}
	var on_finished := func(value: bool) -> void:
		if bool(answer["done"]):
			return
		answer["done"] = true
		answer["rewarded"] = value
	PlatformBridge.ad_finished.connect(on_finished, CONNECT_ONE_SHOT)
	PlatformBridge.show_ad(rewarded)
	var deadline := Time.get_ticks_msec() + BRIDGE_AD_TIMEOUT_MS
	while not bool(answer["done"]) and is_inside_tree():
		if Time.get_ticks_msec() >= deadline:
			break
		await get_tree().process_frame
	if PlatformBridge.ad_finished.is_connected(on_finished):
		PlatformBridge.ad_finished.disconnect(on_finished)
	if not bool(answer["done"]):
		Stats.track("ad_result", {
			"format": "rewarded" if rewarded else "interstitial",
			"placement": "bridge",
			"ok": false,
			"reason": "timeout",
		})
	return bool(answer["rewarded"])


func begin_results() -> void:
	rewarded_watched_this_results = false
	rewarded_attempted_this_results = false
	interstitial_shown_this_results = false
	rewarded_offer_tracked = false


## Called by the results screen when the x2 button becomes visible: the offer
## exists from that moment, not only when it is clicked.
func track_rewarded_offer() -> void:
	if rewarded_offer_tracked:
		return
	rewarded_offer_tracked = true
	Stats.track("ad_offer", {"format": "rewarded", "placement": "results_double"})


## Maps the adapter error to the small vocabulary the dashboard aggregates:
## closed | error | unavailable | timeout.
func _ad_reason(error_code: String) -> String:
	var code := error_code.strip_edges().to_lower()
	if code.is_empty() or code == "not_completed" or code.contains("closed") or code.contains("cancel"):
		return "closed"
	if code.contains("timeout") or code.contains("timed_out"):
		return "timeout"
	if code.contains("unavailable") or code.contains("adapter") or code.contains("not_available"):
		return "unavailable"
	return "error"


func register_rewarded_watched() -> void:
	rewarded_watched_this_results = true
	rewarded_attempted_this_results = true


func can_show_interstitial_after_results() -> bool:
	if ad_showing:
		return false
	# One ad screen per results. A rewarded x2 that was watched, or only
	# attempted, already took that slot.
	if rewarded_watched_this_results or rewarded_attempted_this_results:
		return false
	if interstitial_shown_this_results:
		return false
	# The first two fights never show ads.
	if MetaProgression.known_matches() < MIN_MATCHES_FOR_ADS:
		return false
	# Platform frequency rule: two minutes between interstitials, on every path.
	if interstitial_on_cooldown():
		return false
	# Novice: at most once per 30 minutes. The timestamp is server-owned and
	# shared by all devices; the local value is only a UI cache.
	if MetaProgression.novice and MetaProgression.last_interstitial_at > 0:
		var elapsed := int(Time.get_unix_time_from_system()) - MetaProgression.last_interstitial_at
		if elapsed < NOVICE_INTERSTITIAL_COOLDOWN:
			return false
	if not _interstitial_available():
		return false
	return true


func maybe_show_interstitial_after_results() -> bool:
	if not can_show_interstitial_after_results():
		return false
	interstitial_shown_this_results = true
	return await show_interstitial_ad()


func show_interstitial_ad() -> bool:
	if ad_showing:
		return false
	if interstitial_on_cooldown():
		# Nothing is opened: the store would reject the second screen anyway.
		print("[Ads] interstitial skipped: %.0fs of the %ds cooldown left" % [
			interstitial_cooldown_left(), INTERSTITIAL_COOLDOWN_SEC,
		])
		return false
	if not _interstitial_available():
		var why := "legacy_unavailable"
		if _bridge_ads_active():
			why = str(_bridge_ad_availability(false)["reason"])
		print("[ADS] interstitial not shown reason=%s" % why)
		return false
	ad_showing = true
	var via_bridge := _bridge_ads_active()
	# One offer per attempted interstitial; a failure still counts in the
	# dashboard funnel as not watched.
	Stats.track("ad_offer", {"format": "interstitial", "placement": "results"})
	# Stamped before the provider is asked: a no-fill still counts as an attempt
	# (the platform rule is about screens, and a lost callback must not unlock
	# the next one), and stamped again when it settles so the full two minutes
	# are measured from the end of the ad the player actually saw.
	_last_interstitial_msec = Time.get_ticks_msec()
	# Pause and mute for the whole ad screen. The guard is released on every
	# exit path below — shown, closed early or timed out — so the results screen
	# can never stay frozen behind a missing callback.
	AppFocus.pause_for_overlay(AD_OVERLAY_REASON)
	var shown: bool
	if via_bridge:
		shown = await _bridge_show_ad(false)
	else:
		shown = await Platform.show_interstitial("results")
	AppFocus.resume_after_overlay(AD_OVERLAY_REASON)
	_last_interstitial_msec = Time.get_ticks_msec()
	ad_showing = false
	if shown:
		MetaProgression.last_interstitial_at = int(Time.get_unix_time_from_system())
		NetworkClient.record_interstitial_shown(MetaProgression.player_id)
	else:
		# A completed interstitial is recorded server-side by /ad_interstitial;
		# only the failure is reported from here, so the ad is never counted
		# twice. The reason stays in the dashboard for diagnosing no-fill.
		Stats.track("ad_result", {
			"format": "interstitial",
			"placement": "results",
			"ok": false,
			"reason": _ad_reason("bridge_unavailable" if via_bridge else Platform.get_last_ad_error()),
		})
	var outcome := "ok" if shown else ("not_completed" if via_bridge else _ad_reason(Platform.get_last_ad_error()))
	print("[ADS] interstitial shown=%s reason=%s bridge=%s" % [shown, outcome, via_bridge])
	return shown


func show_rewarded_ad() -> bool:
	if ad_showing:
		return false
	if not _rewarded_available():
		return false
	ad_showing = true
	var via_bridge := _bridge_ads_active()
	# Marked before the adapter runs: whether the store filled the ad, timed out
	# or the player closed it early, the results screen already had its ad.
	rewarded_attempted_this_results = true
	AppFocus.pause_for_overlay(AD_OVERLAY_REASON)
	var rewarded: bool
	if via_bridge:
		rewarded = await _bridge_show_ad(true)
	else:
		rewarded = await Platform.show_rewarded_ad("results_double")
	AppFocus.resume_after_overlay(AD_OVERLAY_REASON)
	# Cleared on success, refusal and timeout alike: a failed reward must leave
	# the x2 button usable instead of disabling it for the rest of the screen.
	ad_showing = false
	var ad_error := "bridge_unavailable" if via_bridge else Platform.get_last_ad_error()
	var ad_detail := "" if via_bridge else Platform.get_last_ad_detail()
	Stats.track("ad_reward", {
		"ok": rewarded,
		"placement": "results_double",
		"error": ad_error,
		"detail": ad_detail,
	})
	# New, dashboard-friendly event: same outcome plus a small reason code.
	# ad_reward stays for the existing probes and the raw event log.
	Stats.track("ad_result", {
		"format": "rewarded",
		"placement": "results_double",
		"ok": rewarded,
		"reason": "" if rewarded else _ad_reason(ad_error),
	})
	if not rewarded:
		print("[Ads] rewarded results_double not completed error=%s detail=%s" % [ad_error, ad_detail])
		return false
	register_rewarded_watched()
	rewarded_ad_completed.emit()
	return true
