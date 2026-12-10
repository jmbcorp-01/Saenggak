-- 팔로우 예약: someone may ask to follow a writer before both have written on
-- 10 days. The ask waits here and becomes a follow the moment both can follow.
CREATE TABLE follow_reservations (
  follower_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  followee_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (follower_id, followee_id),
  CHECK (follower_id <> followee_id)
);
CREATE INDEX follow_reservations_followee_idx ON follow_reservations (followee_id);

-- A follow that started from a reservation. The writer is told "기다리던 N명과
-- 이어졌어요" and the person who reserved "OO님과 이어졌어요".
ALTER TABLE follows ADD COLUMN reserved boolean NOT NULL DEFAULT false;
