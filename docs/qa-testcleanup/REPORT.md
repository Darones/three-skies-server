# QA cleanup after the weapon catalogue was emptied

Branch `feat/test-cleanup`, worktree `C:\myGames3D\three-skies-wt-testcleanup`,
based on `HEAD = 57610e8` (`mobile-ui`). Only `tools/` and
`docs/qa-testcleanup/` were touched: nothing in `scripts/`, `server/`, `art/`,
`ui/`; production was not contacted.

## Why

`scripts/weapon_catalog.gd` now ships `ITEMS = {}` / `ORDER = []` (commit
`ede5a46`): no weapon is sold or owned, every saved equipped weapon id 1-17
resets to 0, and the mage holds the rig's own `1H_Wand`. A group of old
`tools/*Probe` scenes still set those ids, load `WeaponCatalog.get_item(1..17)`
and shoot pictures of a weapon that no longer exists, so they either print
empty catalogue data or hang on `RenderingServer.frame_post_draw` while showing
the standard look.

## Removed (obsolete weapon probes, scene + script)

| Probe | Why it was obsolete |
| --- | --- |
| `BarbarianAxeProbe.tscn` / `barbarian_axe_probe.gd` | hand/lobby proof for catalogue axe **id 16**; the barbarian skin now wears its own rig axes, id 16 does not exist |
| `LegendAxeProbe.tscn` / `legend_axe_probe.gd` | 7-candidate hand fit for **id 17**, tuned `WeaponCatalog` data in memory; no such item |
| `LegendHandProbe.tscn` / `legend_hand_probe.gd` | side-by-side hand fit for **ids 14, 15** |
| `LegendAxeCompare.tscn` / `legend_axe_compare.gd` | compared **14 / 16 / 17**, read `item.get("name")`, `rotation`, `roll`, `lean` from the empty catalogue |
| `LegendAxeLobbyProbe.tscn` / `legend_axe_lobby_probe.gd` | lobby + shop-card proof for **id 17**, loaded `ui/shop/weapons/legendary_axe.png`; that shop card no longer exists and no script references those icons any more |
| `LegendLobbyProbe.tscn` / `legend_lobby_probe.gd` | wardrobe shots with weapons **1..15** equipped |
| `IconTrimProbe.tscn` / `icon_trim_probe.gd` | weapon-icon framing QA for `ui/shop/weapons/*.png`; weapon cards are gone |
| `WeaponProbe.tscn` / `weapon_probe.gd` | 3-class lineup whose only variation was `legendary` = unlock weapons 1-3; nothing left to unlock |

1029 lines of dead probe code removed, 8 scenes. None of the deleted scenes
were referenced anywhere else in the repo (`grep` over `*.gd` / `*.tscn`: the
only other hits were their own `ext_resource` lines and an unrelated old note in
`docs/qa-removebow/REPORT.md`).

## Rewritten

- `tools/ui_glyph_probe.gd` — the shop/inventory glyph probe (shop + inventory +
  rules + settings screens). Two real breakages under the new catalogue:
  - `_seed_player()` built "owned" from `WeaponCatalog.ORDER`, which is now empty,
    so nothing was owned. It now owns every skin (`SkinCatalog.unlock_id(1..7)` =
    101..107) and equips no weapon (`{warrior: 0, mage: 0, fairy: 0}`).
  - `_check_shop_card_gems()` demanded a `RarityGem` inside every `ShopCard_*`.
    Skin cards use the compact caption (`ShopSkinLine` / `ShopSkinLabel`) and
    never draw a rarity gem — that was a weapon-card design. A `ShopCard_skin*`
    is now accepted when it carries a non-empty `ShopSkinLabel`; a weapon card
    (still none) would keep the old gem requirement. Result went from
    `pass=9011 fail=7` (`ShopCard_skin1/2/3/4/5/6/7 has no RarityGem`) to
    `pass=9018 fail=0`.
- `tools/shop_flow_probe.gd` — the JSON report wrote
  `steps["battle"]["weapon_model"] = WeaponCatalog.get_item(0).get("model","")`,
  a permanent `""` now; the dead field and the unused `WeaponCatalog` preload
  were dropped. The behavioural check (`get_equipped_weapon("warrior") == 0`) is
  unchanged.

## Kept on purpose (not weapon probes, or already adapted)

- `ShopCatalogProbe` — the merged shop QA for the empty catalogue + 7 skins; it
  already asserts weapons 1-17 are gone, saved weapons reset to 0, and the seven
  skin cards are sold.
- `LegendShopProbe` — still valuable: buys skins 1/2 through the real
  `/buy_weapon` path against `tools/shop_buy_stub.py`; already rewritten for
  "weapons gone" (`unlocked_weapons = []`). Superseded in coverage by
  `ShopCatalogProbe`, but it is the only probe that exercises the stub server,
  so it stays.
- `ShopSkinProbe`, `InventoryPreviewProbe`, `DarkSkinProbe`, `bot_skin_probe`,
  `bot_skin_net_probe`, `bot_skin_warmup_check` — skins / inventory / bots; not
  touched.
- `bow_hand_probe.gd`, `inspect_legendary_bow.gd`, `bow_preview.gd` — they work
  on the `LegendaryBow.tscn` / `Elven_Recurve_Bow_legendary.glb` **asset**,
  which still exists and is still listed in `scripts/warmup_flow.gd`. Not a
  catalogue id, so they still do something useful.

## Left with stale weapon seeds (harmless, on purpose)

These still write old ids, but they only seed "look" state that
`MetaProgression._valid_weapon_id()` clamps to 0, so they render the standard
look and their layout checks are unaffected. Rewriting them would change the
heroes they shoot (skins instead of the base look) and risk the golden frames,
so they were left alone and are listed here instead:

| File | Stale line(s) |
| --- | --- |
| `noncombat_ui_probe.gd` | `unlocked_weapons [1..9, 101, 102]`, `equipped_weapons {4, 3, 2}` |
| `skills_line_probe.gd` | same |
| `touch_scroll_probe.gd` | same |
| `shop_layout_probe.gd` | `unlocked_weapons [1..9, 101, 102]` |
| `shop_plate_probe.gd` | `unlocked_weapons [1..9, 101, 102]` |
| `huntress_skill_probe.gd` | `unlocked_weapons [1..9]`, then equips fairy 0 |
| `mage_shot_probe.gd`, `warrior_shot_probe.gd` | `unlocked_weapons [1, 2, 3]` |
| `inventory_preview_probe.gd` | `equipped_weapons["warrior"] = 4` (leftover audit shot), plus a `staff_wizard_model.glb` icon render |
| `weapon_tuner.gd` | dev tuner with `battle_axe/longsword/staff_wizard` presets that no longer attach; it is a tool, not a probe, kept so the live tuning UI is not lost |

`profile_read_probe.gd` only copies `unlocked_weapons` / `equipped_weapons` into
its report; nothing to fix.

## Verification (run in the worktree)

```
godot --headless --path . --quit                        -> exit 0, no ERROR/Parse output
godot --headless --path . tools/ShopCatalogProbe.tscn -- --layout=1440x734
                                                        -> SHOP_CATALOG_FAILURES=0, exit 0
godot --headless --path . tools/ShopSkinProbe.tscn      -> SHOP_SKIN_FAILURES=0, exit 0
godot_console --path . tools/InventoryPreviewProbe.tscn -> INVENTORY_PREVIEW_FAILURES=0, exit 0
godot_console --path . tools/DarkSkinProbe.tscn         -> DARKSKIN_PROBE_FAILURES=0, DARKSKIN_PROBE_DONE, exit 0
godot_console --path . tools/UiGlyphProbe.tscn          -> UI_GLYPH checks pass=9018 fail=0, UI_GLYPH_RESULT=PASS
```

`InventoryPreviewProbe`, `DarkSkinProbe` and `UiGlyphProbe` need a real window:
they `await RenderingServer.frame_post_draw`, so under `--headless` they hang
(that is why the first `DarkSkinProbe` run looked stuck). Everything else runs
headless.

Note on the environment: a fresh worktree has no `.godot/` and no `*.import`
sidecars (they are not tracked). Before the runs above, `godot --headless --path
. --import` was executed once; without it `assets/fonts/*.ttf` fail to load,
`fantasy_theme.tres` and `warm_scheduler.gd` fail to parse, and `lobby.gd` stops
compiling, which makes *every* UI probe fail for the wrong reason.

## Open point for the owner

The task brief said the Minion became the free default of Darkness. That change
is **not** in this branch: `scripts/skin_catalog.gd` still lists skin 5
(`Скелет-миньон`) at price 1500 with no free/default handling anywhere
(`MetaProgression`, `server/`, docs all agree), and `ShopCatalogProbe` asserts
that state and passes. Since `scripts/` was out of scope, the probes were left
matching the code that is actually here. If the free-Minion change lands, its
owner needs to update `EXPECTED[5]` in `tools/shop_catalog_probe.gd` (price +
label) and the "skin 5 is bought" loop in `_check_purchase_gate`, plus the skin
card count expectations.
