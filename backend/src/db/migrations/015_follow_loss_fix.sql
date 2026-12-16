-- Until now any lock was recorded as a follow loss, also when a writer fell
-- under 10 writing days by deleting a post. A loss makes the count start over,
-- so such writers saw "-4일 더 쓰면" with 14 writing days. Only 3 filter
-- blocks in 30 days are a loss (FOLLOW.md): drop the rows that had no such
-- blocks behind them. Each reader's flag is set right again on their next
-- GET /me or post.
DELETE FROM follow_losses l
WHERE (
  SELECT count(*) FROM posts p
  WHERE p.author_id = l.author_id AND p.status = 'blocked'
    AND p.blocked_reason IS DISTINCT FROM 'classifier_declined'
    AND p.created_at <= l.lost_at
    AND p.created_at > l.lost_at - interval '30 days'
) < 3;
