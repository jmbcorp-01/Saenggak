-- The admin console: suspensions that end by themselves, and notes admins
-- keep on a person.

-- Null with suspended_at set = until lifted by hand.
ALTER TABLE users ADD COLUMN suspended_until timestamptz;

CREATE TABLE admin_notes (
  id       bigserial PRIMARY KEY,
  user_id  uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,  -- who the note is about
  admin_id uuid NOT NULL,
  body     text NOT NULL,
  at       timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX admin_notes_user_idx ON admin_notes (user_id, at DESC);
