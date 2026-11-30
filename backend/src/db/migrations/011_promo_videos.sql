-- Promo videos: hand-drawn HTML scenes rendered to vertical video every
-- morning (promo/ and .github/workflows/promo-video.yml), reviewed and
-- scored, then posted by an admin or, when an admin turned it on and the
-- score passes, by the promo agent.

CREATE TABLE promo_videos (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  day           date NOT NULL,                    -- Korea day it was made for
  template      text NOT NULL,
  persona_id    uuid REFERENCES personas(id) ON DELETE SET NULL,
  script        jsonb NOT NULL,                   -- { lines, question, tagline }
  caption       text NOT NULL DEFAULT '',
  status        text NOT NULL DEFAULT 'brief'
                CHECK (status IN ('brief', 'rendered', 'approved', 'skipped', 'posted', 'failed', 'expired')),
  video_key     text,
  poster_key    text,
  frame_keys    jsonb NOT NULL DEFAULT '[]',
  checks        jsonb NOT NULL DEFAULT '{}',      -- what the renderer measured
  score         integer,                          -- 0 to 100, once reviewed
  review        jsonb,                            -- the review's parts and notes
  auto          boolean NOT NULL DEFAULT false,   -- approved by score, not by an admin
  link_code     text NOT NULL,
  scheduled_for timestamptz,
  posted        jsonb NOT NULL DEFAULT '{}',      -- channel -> id of the post there
  error         text,
  decided_by    uuid,
  decided_at    timestamptz,
  created_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX promo_videos_status_idx ON promo_videos (status, day DESC);
CREATE INDEX promo_videos_day_idx ON promo_videos (day);

-- Settings an admin changes on the console, by name.
CREATE TABLE promo_settings (
  key        text PRIMARY KEY,
  value      jsonb NOT NULL,
  updated_by uuid,
  updated_at timestamptz NOT NULL DEFAULT now()
);
-- Auto-posting stays off until an admin turns it on.
INSERT INTO promo_settings (key, value) VALUES
  ('video_auto', '{"enabled": false, "threshold": 85, "perDay": 1, "channels": ["youtube", "instagram", "tiktok", "threads"]}');
