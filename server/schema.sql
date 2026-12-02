-- Three Skies server schema.
-- Apply with: psql "$DATABASE_URL" -f schema.sql

CREATE TABLE IF NOT EXISTS players (
    id SERIAL PRIMARY KEY,
    nickname TEXT NOT NULL,
    sky_shards INTEGER NOT NULL DEFAULT 0,
    unlocked_wings TEXT NOT NULL DEFAULT '',
    unlocked_weapons TEXT NOT NULL DEFAULT ''
);

ALTER TABLE players ADD COLUMN IF NOT EXISTS unlocked_weapons TEXT NOT NULL DEFAULT '';
ALTER TABLE players ADD COLUMN IF NOT EXISTS last_compensation_at TIMESTAMPTZ;
ALTER TABLE players ADD COLUMN IF NOT EXISTS nickname_custom BOOLEAN DEFAULT FALSE;
ALTER TABLE players ADD COLUMN IF NOT EXISTS session_token TEXT;
ALTER TABLE players ADD COLUMN IF NOT EXISTS matches_played INTEGER DEFAULT 0;
ALTER TABLE players ADD COLUMN IF NOT EXISTS novice BOOLEAN DEFAULT FALSE;
-- platform is the storefront a profile belongs to: 'standalone' is the direct
-- (own-site) build and doubles as 'direct'; 'vk', 'ok' and 'pikabu' are the
-- platform builds. Identity is unique per (platform, external_id).
ALTER TABLE players ADD COLUMN IF NOT EXISTS platform TEXT NOT NULL DEFAULT 'standalone';
ALTER TABLE players ADD COLUMN IF NOT EXISTS external_id TEXT;
ALTER TABLE players ADD COLUMN IF NOT EXISTS level INTEGER DEFAULT 1;
ALTER TABLE players ADD COLUMN IF NOT EXISTS char_levels JSONB NOT NULL DEFAULT '{"warrior":1,"mage":1,"fairy":1}'::jsonb;
ALTER TABLE players ADD COLUMN IF NOT EXISTS char_xps JSONB NOT NULL DEFAULT '{"warrior":0,"mage":0,"fairy":0}'::jsonb;
ALTER TABLE players ADD COLUMN IF NOT EXISTS tutorial_completed BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE players ADD COLUMN IF NOT EXISTS tutorial_skipped BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE players ADD COLUMN IF NOT EXISTS tutorial_battles_used INTEGER NOT NULL DEFAULT 0;
ALTER TABLE players ADD COLUMN IF NOT EXISTS progress_initialized BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE players ADD COLUMN IF NOT EXISTS last_interstitial_at TIMESTAMPTZ;
ALTER TABLE players ADD COLUMN IF NOT EXISTS last_seen_at TIMESTAMPTZ;
ALTER TABLE players ADD COLUMN IF NOT EXISTS nickname_hidden BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE players ADD COLUMN IF NOT EXISTS banned BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE players ADD COLUMN IF NOT EXISTS ban_reason TEXT NOT NULL DEFAULT '';
-- Manual moderation warnings: a counter plus the reason and time of the last one.
ALTER TABLE players ADD COLUMN IF NOT EXISTS warnings INTEGER NOT NULL DEFAULT 0;
ALTER TABLE players ADD COLUMN IF NOT EXISTS last_warning_reason TEXT NOT NULL DEFAULT '';
ALTER TABLE players ADD COLUMN IF NOT EXISTS last_warning_at TIMESTAMPTZ;
-- created_at is when the profile was first registered (VK, OK, Pikabu or the
-- direct build). Existing rows are marked old so the dashboard's per-platform
-- "new players" never counts veterans after this migration.
ALTER TABLE players ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ;
UPDATE players SET created_at = '1970-01-01 00:00:00+00' WHERE created_at IS NULL;
ALTER TABLE players ALTER COLUMN created_at SET DEFAULT NOW();
ALTER TABLE players ALTER COLUMN sky_shards SET DEFAULT 0;
ALTER TABLE players ALTER COLUMN unlocked_wings SET DEFAULT '';
ALTER TABLE players ALTER COLUMN unlocked_weapons SET DEFAULT '';

-- M2: platform identity. Old rows remain standalone profiles; VK rows are
-- identified by (platform='vk', external_id=vk_user_id).
UPDATE players SET platform = 'standalone' WHERE platform IS NULL OR platform = '';
UPDATE players SET external_id = id::text
WHERE platform = 'standalone' AND external_id IS NULL;
UPDATE players SET progress_initialized = TRUE
WHERE platform <> 'standalone' AND progress_initialized = FALSE;
CREATE UNIQUE INDEX IF NOT EXISTS players_platform_external_id_idx
ON players (platform, external_id)
WHERE external_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS matches (
    id BIGSERIAL PRIMARY KEY,
    room_id BIGINT NOT NULL,
    player_id BIGINT NOT NULL,
    team INTEGER NOT NULL,
    won BOOLEAN NOT NULL,
    played_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS matches_player_id_idx ON matches (player_id);
CREATE INDEX IF NOT EXISTS matches_room_id_idx ON matches (room_id);
ALTER TABLE matches ADD COLUMN IF NOT EXISTS rewarded BOOLEAN DEFAULT FALSE;
ALTER TABLE matches ADD COLUMN IF NOT EXISTS rewarded_bonus BOOLEAN DEFAULT FALSE;
ALTER TABLE matches ADD COLUMN IF NOT EXISTS reward_shards INTEGER DEFAULT 0;
ALTER TABLE matches ADD COLUMN IF NOT EXISTS reward_xp INTEGER DEFAULT 0;
ALTER TABLE matches ADD COLUMN IF NOT EXISTS reward_character TEXT DEFAULT '';

-- Daily-quest counters. Every value is derived from server-validated match
-- events (see ws.go); the client never reports them. No unique index on
-- (room_id, player_id) in this wave: old deployments contain duplicates and
-- reward idempotency is already guarded by SELECT ... FOR UPDATE.
ALTER TABLE matches ADD COLUMN IF NOT EXISTS duration_sec INTEGER NOT NULL DEFAULT 0;
ALTER TABLE matches ADD COLUMN IF NOT EXISTS kills INTEGER NOT NULL DEFAULT 0;
ALTER TABLE matches ADD COLUMN IF NOT EXISTS deaths INTEGER NOT NULL DEFAULT 0;
ALTER TABLE matches ADD COLUMN IF NOT EXISTS damage INTEGER NOT NULL DEFAULT 0;
ALTER TABLE matches ADD COLUMN IF NOT EXISTS crystals INTEGER NOT NULL DEFAULT 0;
ALTER TABLE matches ADD COLUMN IF NOT EXISTS shells INTEGER NOT NULL DEFAULT 0;
ALTER TABLE matches ADD COLUMN IF NOT EXISTS shop_items INTEGER NOT NULL DEFAULT 0;
ALTER TABLE matches ADD COLUMN IF NOT EXISTS class_key TEXT NOT NULL DEFAULT '';

CREATE TABLE IF NOT EXISTS payments (
    id BIGSERIAL PRIMARY KEY,
    platform TEXT NOT NULL,
    external_id TEXT NOT NULL,
    order_id TEXT NOT NULL,
    item_id TEXT NOT NULL,
    shards INTEGER NOT NULL,
    amount INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (platform, order_id)
);

CREATE INDEX IF NOT EXISTS payments_external_id_idx ON payments (platform, external_id);

-- Pikabu (games.pikabu.ru) purchases. The client sends purchase.getSignedData()
-- as a JWT; the server verifies the HS256 signature and grants shards once per
-- purchase_id. is_test marks sandbox purchases: they are credited, but revenue
-- statistics must skip them.
CREATE TABLE IF NOT EXISTS purchases (
    purchase_id   TEXT PRIMARY KEY,
    player_id     BIGINT NOT NULL,
    product_id    TEXT NOT NULL,
    is_consumable BOOLEAN NOT NULL DEFAULT FALSE,
    is_test       BOOLEAN NOT NULL DEFAULT FALSE,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS purchases_player_id_idx ON purchases (player_id);
CREATE INDEX IF NOT EXISTS purchases_created_idx ON purchases (created_at);

-- Pikabu Studio product id -> shards. Seeded with the project's own SKUs
-- (shards_100 … shards_10000, step 100) as placeholders; real Studio ids are
-- added here or override a seeded row without a server rebuild.
CREATE TABLE IF NOT EXISTS pikabu_products (
    product_id TEXT PRIMARY KEY,
    shards     INTEGER NOT NULL,
    title      TEXT NOT NULL DEFAULT ''
);

INSERT INTO pikabu_products (product_id, shards, title)
SELECT 'shards_' || n, n, n || ' осколков'
FROM generate_series(100, 10000, 100) AS n
ON CONFLICT (product_id) DO NOTHING;

-- In-game "Пожаловаться" reports and manual moderation decisions.
CREATE TABLE IF NOT EXISTS reports (
    id BIGSERIAL PRIMARY KEY,
    reporter_id BIGINT NOT NULL,
    reported_nickname TEXT NOT NULL,
    reason TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE reports ADD COLUMN IF NOT EXISTS reported_player_id BIGINT;
ALTER TABLE reports ADD COLUMN IF NOT EXISTS room_id BIGINT;
ALTER TABLE reports ADD COLUMN IF NOT EXISTS status TEXT NOT NULL DEFAULT 'open';
ALTER TABLE reports ADD COLUMN IF NOT EXISTS action TEXT NOT NULL DEFAULT '';
ALTER TABLE reports ADD COLUMN IF NOT EXISTS resolved_at TIMESTAMPTZ;

CREATE INDEX IF NOT EXISTS reports_created_idx ON reports (created_at);
CREATE INDEX IF NOT EXISTS reports_status_idx ON reports (status, created_at);
CREATE INDEX IF NOT EXISTS reports_reported_player_idx ON reports (reported_player_id);

-- Daily quests (docs/DAILY-QUESTS-SPEC.md). One row per player per quest day
-- (04:00 MSK to 03:59 MSK); the three quest rows live in daily_quests.
CREATE TABLE IF NOT EXISTS daily_quest_days (
    player_id        BIGINT NOT NULL REFERENCES players(id) ON DELETE CASCADE,
    quest_day        DATE   NOT NULL,
    seed             BIGINT NOT NULL,
    reroll_seq       SMALLINT NOT NULL DEFAULT 0,
    free_reroll_used BOOLEAN  NOT NULL DEFAULT FALSE,
    paid_rerolls     SMALLINT NOT NULL DEFAULT 0,
    completed_count  SMALLINT NOT NULL DEFAULT 0,
    all_done_bonus   BOOLEAN  NOT NULL DEFAULT FALSE,
    created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (player_id, quest_day)
);
CREATE INDEX IF NOT EXISTS daily_quest_days_day_idx ON daily_quest_days (quest_day);

CREATE TABLE IF NOT EXISTS daily_quests (
    player_id     BIGINT NOT NULL,
    quest_day     DATE   NOT NULL,
    slot          SMALLINT NOT NULL,
    template_id   TEXT NOT NULL,
    metric        TEXT NOT NULL,
    target        INTEGER NOT NULL,
    progress      INTEGER NOT NULL DEFAULT 0,
    reward_shards SMALLINT NOT NULL,
    reward_xp     SMALLINT NOT NULL,
    rerolled      BOOLEAN NOT NULL DEFAULT FALSE,
    completed_at  TIMESTAMPTZ,
    PRIMARY KEY (player_id, quest_day, slot),
    FOREIGN KEY (player_id, quest_day)
        REFERENCES daily_quest_days (player_id, quest_day) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS daily_quests_day_idx ON daily_quests (quest_day);

-- One claimed weekly reward per player per week: the primary key is the
-- idempotency guard, so a replayed weekly_claim never pays twice.
CREATE TABLE IF NOT EXISTS weekly_grants (
    player_id   BIGINT NOT NULL REFERENCES players(id) ON DELETE CASCADE,
    week_start  DATE   NOT NULL,
    tier        SMALLINT NOT NULL,
    reward_kind TEXT NOT NULL,
    item_id     INTEGER NOT NULL DEFAULT 0,
    shards      INTEGER NOT NULL DEFAULT 0,
    granted_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (player_id, week_start)
);
