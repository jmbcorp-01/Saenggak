-- 퍼가기 (quote): a post of one typed line that carries someone else's post.
-- Quotes are posts so they share the feed, blocks, reports and deletion, but
-- they never count as writing days, posts or levels (kind = 'post' only).

ALTER TABLE posts ADD COLUMN kind text NOT NULL DEFAULT 'post' CHECK (kind IN ('post', 'quote'));
-- The quoted post. Set to null when that post is deleted; the quote then shows
-- that the original is gone.
ALTER TABLE posts ADD COLUMN quote_of uuid REFERENCES posts(id) ON DELETE SET NULL;
ALTER TABLE posts ADD CONSTRAINT posts_quote_kind_chk CHECK (kind = 'quote' OR quote_of IS NULL);

CREATE INDEX posts_quote_of_idx ON posts (quote_of, created_at DESC) WHERE kind = 'quote';
-- One published quote per person and post.
CREATE UNIQUE INDEX posts_quote_once_idx ON posts (author_id, quote_of)
  WHERE kind = 'quote' AND status = 'published' AND quote_of IS NOT NULL;

CREATE OR REPLACE VIEW writing_days AS
  SELECT author_id, count(DISTINCT local_date) AS days
  FROM posts WHERE status = 'published' AND kind = 'post'
  GROUP BY author_id;
