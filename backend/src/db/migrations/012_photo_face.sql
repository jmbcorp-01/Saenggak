-- Whether the profile photo is the person's own face, taken with the camera
-- and checked for one clear face. Album photos are allowed too but count as
-- false; a true photo gives the person's posts a small lift in 추천.
ALTER TABLE users ADD COLUMN photo_face boolean NOT NULL DEFAULT false;
-- Every photo so far was taken with the camera and passed the face check.
UPDATE users SET photo_face = true WHERE photo_key IS NOT NULL;
