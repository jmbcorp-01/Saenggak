# 퍼가기 (quote) policy

Saenggak has no comments. 퍼가기 is the one way to react to someone's post in
words: a reader adds **one hand-typed line** and the line goes to the feed as
the reader's own post, carrying the original. Approved by the owner on
2026-12-10 (mockups in the project's `design/quote-repost/`).

The rules live in `backend/src/rules/quote.ts` and `app/lib/core/quote_rules.dart`,
which must stay identical. The server enforces everything; the app only
checks early to keep the button off.

## What a 퍼가기 is

| Rule | Value | Where |
|---|---|---|
| Quote only | There is no plain repost; a line is required. | `publishQuote` |
| Line length | 5 to 80 Korean characters, 10 to 160 Latin (weighted units 10 to 160) | `QUOTE_MIN_UNITS`, `QUOTE_MAX_UNITS` |
| One line | Line breaks and runs of spaces become one space. | `tidyQuote` |
| Hand typing | Same typing session and human check as a post; no paste. | `evaluate` |
| No copying | A line whose letters appear in the original, in order, is refused (`copied`). Lines of only marks count as too short. | `checkQuote` |
| Content filter | Judged as a reaction to the original (the original is given as context): insults at the writer, sexual content, crime, spam or empty text are blocked. Blocked lines are kept as blocked quotes and count toward losing follow permission, like posts. | `QUOTE_SYSTEM` in `contentFilter.ts` |
| Who | Not your own post. Not a quote of a quote: the app quotes the carried original instead. Not across a block. | `publishQuote`, `quoteTarget` |
| Once | One published quote per person and post (`posts_quote_once_idx`). | migration 013 |
| No editing | A line is deleted and written again. | `editPost` |
| Rate limit | Counts as a write (20 an hour) and as a `post` action for the human-check risk score. | `prepare` |

A quote is stored in `posts` with `kind = 'quote'` and `quote_of`, so blocks,
reports, suspension, deletion and account erasure work the same as for posts.
When the original is deleted, `quote_of` becomes null and the line shows that
the original is gone.

A quote is **not** a writing day, a post count, a level step or a first-used
phrase, has no embedding (never a similar thought or a search hit), and is
never shared on Saenggak's public pages or promo channels.

## Who sees what

- **Everyone:** the line with the original as a small card; under a post,
  "{name}님(등)이 한 줄을 덧붙였어요" with up to three faces, people the reader
  follows first. **Never a number.**
- **The writer only:** how many passed their post on (`quoteCount`) and how
  many in the last day (`quotesLastDay`), on the post and on its 내 글 page
  marked "나에게만 보여요", with the list of added lines.
- **Notifications:** the writer gets a 'quote' notification and a push alert
  (under the 공감 push setting).

## Feed

- 추천 and 팔로잉 fold repeats (`foldQuotes`): a line whose original is
  already on the page is left out, since the original shows who quoted it,
  and of several lines on one original only the first stays. Author pages show
  every line.
- A line carrying a post in another language shows that post translated.

## 추천 score

Each post's score (thought score, 공감, age, taste, face photo) is multiplied by

    1 + w × ln(1 + Σ weight)              w = 1  (QUOTE_LIFT_WEIGHT)

    weight of one quote = 0.5^(hours since the quote / 24)       recency, half-life 24 h
                        × 0.5^(earlier quotes by the same person
                               of the same writer in the 7 days before)   repeat decay
                        × 0.5 if the quoter and the writer follow each other

Only published quotes of the last 30 days count. The log keeps a few quotes
meaningful for new writers while many quotes add little more, so popular
posts do not run away. The SQL is in `rankedFeed` in
`backend/src/services/repository.ts` and mirrors `quoteWeight` / `quoteLift`.

## API

- `POST /posts { text, session, quoteOf }` → `201 { id, typingMs, quote: true }`;
  errors `422 invalid_quote { verdict: too_short | too_long | copied }`,
  `400 self`, `400 not_quotable`, `409 already_quoted`, `404 not_found`, and
  the usual `not_human`, `blocked`, `rate_limited`, `filter_unavailable`, `428 human_check`.
- `GET /posts/{id}/quotes?lang=&cursor=` → the lines on a post, newest first.
- Feed items gain `kind: 'quote'`, `quoteOf`, `quotedBy`, `quotedByMe`, and on
  the reader's own posts `quoteCount`, `quotesLastDay`.

Apps before this change show a line as a short post without its card, and a
'quote' notification with the 공감 wording.
