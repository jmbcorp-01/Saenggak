-- Finding the people who would use Saenggak and where they gather, for the
-- admin's outreach. Nothing here is sent anywhere: an admin reads the
-- drafts and posts or sends them by hand.

-- A group of likely users: an age band, a gender (or any), interests and
-- habits, and the words to search for where they gather. Claude suggests
-- them as 'suggested'; an admin makes one 'active' to work on it.
CREATE TABLE personas (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name        text NOT NULL,
  age_band    text NOT NULL DEFAULT '',          -- '20대', '20-34', ...
  gender      text NOT NULL DEFAULT 'any' CHECK (gender IN ('any', 'female', 'male')),
  interests   text NOT NULL DEFAULT '',          -- comma separated
  description text NOT NULL DEFAULT '',          -- who they are, their day
  why         text NOT NULL DEFAULT '',          -- why Saenggak fits them
  keywords    text NOT NULL DEFAULT '',          -- comma separated search words
  status      text NOT NULL DEFAULT 'suggested' CHECK (status IN ('suggested', 'active', 'archived')),
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX personas_status_idx ON personas (status, created_at DESC);

-- Where a persona gathers: a hashtag, a channel, a cafe, a community or a
-- publication. 'verified' is true when it came from a search API with real
-- numbers; Claude's suggestions are false until an admin checks them.
CREATE TABLE outreach_places (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  persona_id    uuid NOT NULL REFERENCES personas(id) ON DELETE CASCADE,
  kind          text NOT NULL CHECK (kind IN ('hashtag', 'youtube', 'instagram', 'tiktok', 'cafe', 'community', 'blog', 'media', 'other')),
  name          text NOT NULL,
  url           text NOT NULL DEFAULT '',
  audience      text NOT NULL DEFAULT '',        -- '구독자 12만명', '관련 글 34개'
  audience_size bigint,
  note          text NOT NULL DEFAULT '',
  source        text NOT NULL CHECK (source IN ('claude', 'youtube', 'naver', 'admin')),
  verified      boolean NOT NULL DEFAULT false,
  status        text NOT NULL DEFAULT 'new'
                CHECK (status IN ('new', 'drafted', 'contacted', 'replied', 'joined', 'declined', 'skipped')),
  draft         text NOT NULL DEFAULT '',
  link_code     text,                            -- its own invite link, made with the first draft
  contacted_at  timestamptz,
  created_at    timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX outreach_places_name_idx ON outreach_places (persona_id, kind, lower(name));
CREATE INDEX outreach_places_persona_idx ON outreach_places (persona_id, status);

-- Which persona a link code was made for, so sign-ups add up per persona.
ALTER TABLE link_codes ADD COLUMN persona_id uuid REFERENCES personas(id) ON DELETE SET NULL;
CREATE INDEX link_codes_persona_idx ON link_codes (persona_id);
