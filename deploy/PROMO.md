# Growth without ad spend: running the promo agent

The promo agent brings people to Saenggak through Saenggak's own Instagram
and Threads accounts, public post pages and invite links. It never posts a
writer's words unless the writer turned on sharing (Settings > 공유와 초대 >
생각 공식 계정에 내 글 소개 허용), and never without an admin's approval.

## What runs on its own

| When (Korea time) | Job | What it does |
| --- | --- | --- |
| Every day 07:00 | `pick` | Takes down items whose writer turned sharing off or deleted the post, then picks up to 5 posts from the last 3 days (one per writer, well received, never reported, a writer at most once in 14 days) and drafts a caption for each with Claude. |
| Every hour at :05 | `publish` | Posts approved items whose time has come (21:00 by default) to every connected account. A channel already posted is never posted again. |
| Monday 06:00 | `questions` | Drafts daily questions for the next 14 days. None show until an admin approves them. |
| Sunday 05:00 | `tokens` | Refreshes the long-lived Instagram and Threads tokens before they expire. |

## The admin's daily routine (about 5 minutes)

In the app: Settings > 관리자 페이지.

1. **홍보 > 승인 대기**: read each picked post, edit the caption if needed, then
   승인 (approve) or 건너뛰기 (skip). Approving draws the card image and
   schedules the post for 21:00 Korea time.
2. **홍보 > 지난 것**: an item marked 직접 지워야 함 was posted and its writer
   has since turned sharing off or deleted it. Delete it on Instagram and
   Threads by hand, then tap 지웠어요. Neither API lets the agent delete it.
3. **오늘의 질문**, once a week: approve or edit the drafts.
4. **대시보드** and **유입 링크**: see sign-ups, D1/D7/D30 return rates and
   which channel brought people who stayed.

Without connected accounts the agent still picks and an admin still
approves; copy the caption and card address from 예약 and post by hand,
then tap 직접 올렸어요.

## Connecting Instagram and Threads (one time)

Both need a Meta developer app. Use Saenggak's own business accounts, never a
person's.

1. Make the Instagram account a **professional (business or creator)
   account**, and create the Threads profile from it.
2. At developers.facebook.com, create an app of type **Business**, and add
   the **Instagram API with Instagram login** and **Threads API** use cases.
3. Ask for these permissions:
   - Instagram: `instagram_business_basic`, `instagram_business_content_publish`
   - Threads: `threads_basic`, `threads_content_publish`

   While the app is in development mode it can post to accounts added as
   testers, which is enough for Saenggak's own accounts.
4. Generate a **long-lived token** for each (Instagram: in the app dashboard
   under API setup with Instagram login; Threads: through the Threads API
   token tool or the OAuth flow, then exchange it for a long-lived token).
   Note the user id each one returns.
5. In the AWS Secrets Manager console, open the secret named in the deploy
   summary as *Instagram and Threads tokens* (`SocialTokens…`), choose
   **Retrieve secret value > Edit**, and replace the placeholders:

   ```json
   {
     "threadsUserId": "…",
     "threadsToken": "…",
     "instagramUserId": "…",
     "instagramToken": "…"
   }
   ```

   Leave a pair as `REPLACE` to skip that channel. No redeploy is needed; the
   홍보 tab shows which accounts are connected.

The `tokens` job refreshes both tokens every week, so they do not expire as
long as it keeps running. If a token does expire, paste a new one the same
way.

## Links and the app stores

- Every invite link is `https://saenggak.app/i/{code}`. It records the click
  (only the code and the kind of device) and offers the App Store, Google
  Play and the web app. The web button carries the code (`/?c=CODE`), and the
  new profile screen fills it in.
- `https://saenggak.app/get` sends an iPhone to the App Store and an Android
  phone to Google Play, and shows a computer a page with both. The web start
  screen's QR code (on a computer) and 앱 설치하기 button (on a phone) use it.
- The store links default to `https://apps.apple.com/app/id6839521849` and
  `https://play.google.com/store/apps/details?id=app.saenggak`. Set the GitHub
  Actions variables `IOS_APP_URL` or `ANDROID_APP_URL` only to override them. Then rerun the
  deploy.
- People installing from a store type the invite code on the profile screen
  themselves; the store does not pass it on.
- Public post pages (`/p/{id}`) exist only for posts whose writer allows
  sharing, and `/sitemap-posts.xml` lists them for search engines.

## Growth goals and outreach targets

Two admin console pages (/admin, under 성장) for reaching people by hand.

- **성장 목표**: how many people are on Saenggak now, the next of the 10, 100,
  1,000 and 10,000 goals, the pace over the last two weeks with the days left
  at that pace, when each goal was reached, and a short list of what to do
  at the current stage.
- **홍보 대상**: groups of people likely to write on Saenggak (an age band, a
  gender or any, interests, who they are and why the app fits), and where
  each group gathers.
  1. **Claude에게 추천받기** suggests groups. They arrive as 추천 (검토 필요);
     tap 사용 on the ones worth working on, or add one with 새 묶음.
  2. **모이는 곳 찾기** looks for places: Claude suggests hashtags,
     communities, cafes and media (marked 직접 확인 필요, since they are
     guesses), and each search API with a key finds real ones with numbers
     for the group's first three search words.
  3. **홍보글 쓰기** drafts a message for one place, with the place's own
     invite link (`/i/o-…`), so clicks and sign-ups add up per place and per
     group. Edit it, copy it, send or post it yourself, then tap 보냈어요.

Nothing on these pages is sent automatically. Messages to people go out by
hand: Korean law (정보통신망법 제50조) forbids advertising messages without
the recipient's consent, and cafes and communities have their own rules for
promotion boards.

### Search keys (optional)

Without keys only Claude's suggestions appear. To find real channels and
cafes, add these to the same *Instagram and Threads tokens* secret
(`SocialTokens…`) in the Secrets Manager console, next to the Meta values:

```json
{
  "youtubeApiKey": "…",
  "naverClientId": "…",
  "naverClientSecret": "…"
}
```

- **YouTube**: in the Google Cloud console, enable **YouTube Data API v3**
  and create an API key (restrict it to that API). The free quota is 10,000
  units a day; one search for a group uses about 300.
- **Naver**: at developers.naver.com, register an application with the
  **검색** API and copy its Client ID and Client Secret. The free quota is
  25,000 calls a day.

No redeploy is needed; the page shows which searches are on.

## Cost

The agent adds a few Lambda runs a day, a handful of short Claude calls and
one secret: about $5–10 a month in total at launch traffic.
