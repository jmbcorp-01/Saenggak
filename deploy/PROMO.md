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
| Every day 04:30 | `videoBriefs`, `videoRendered` | GitHub Actions renders today's promo videos and the agent scores them (see *Promo videos*). |
| Every hour at :05 | `publish` (videos) | Posts approved videos whose time has come to the chosen, connected video accounts. |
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
person's. The accounts are then connected from the console, the same way as
YouTube and TikTok: 홍보 (or 홍보 영상) > **계정 연결**.

1. Make the Instagram account a **professional (business or creator)
   account**, and create the Threads profile from it.
2. At developers.facebook.com, create an app of type **Business**, and add
   the **Instagram API with Instagram login** and **Threads API** use cases.
3. Permissions:
   - Instagram: `instagram_business_basic`, `instagram_business_content_publish`
   - Threads: `threads_basic`, `threads_content_publish`

   While the app is in development mode it can post to accounts that have a
   role on it (Instagram tester, Threads tester), which is enough for
   Saenggak's own accounts. Add them under **App roles**, then accept the
   invitation in Instagram (Settings > Website permissions > Tester invites)
   and in Threads (Settings > Account > Website permissions).
4. Redirect addresses (the console's account panel shows them with a copy
   button):
   - Threads use case > Settings > **Redirect Callback URLs**:
     `https://saenggak.app/admin/connect/threads`
   - Instagram use case > API setup with Instagram login > Set up Instagram
     business login > **OAuth redirect URIs**:
     `https://saenggak.app/admin/connect/instagram`
5. In the console's account panel paste, per channel, the app id and secret
   and press 앱 정보 저장, then 연결하기:
   - Threads: the **Threads app ID** and **Threads app secret** (Threads use
     case > Settings).
   - Instagram: the **Instagram app ID** and **Instagram app secret** (API
     setup with Instagram login). These are not the Facebook app id.

   The server swaps the sign-in for a 60-day token, keeps it with the user id
   in the *Instagram and Threads tokens* secret (`SocialTokens…`), and the
   panel shows the username.

The `tokens` job refreshes both tokens every week, so they do not expire as
long as it keeps running. If a token does expire, press 다시 연결.

Accounts set up by hand in the secret (`threadsUserId`/`threadsToken`,
`instagramUserId`/`instagramToken`) keep working and show as connected.

## Links and the app stores

- Every invite link is `https://saenggak.app/i/{code}`. It records the click
  (only the code and the kind of device) and offers the App Store, Google
  Play and the web app. The web button carries the code (`/?c=CODE`), and the
  new profile screen fills it in.
- `https://saenggak.app/get` sends an iPhone to the App Store and an Android
  phone to Google Play, and shows a computer a page with both. The web start
  screen's QR code (on a computer) and 앱 설치하기 button (on a phone) use it.
- `https://saenggak.app/challenge` is the January 2027 writing challenge
  (31일 한 줄 쓰기): how to take part, the day's question and all 31. The
  questions are the approved ones in 오늘의 질문, so editing one on the console
  changes the page and the app together. Link to it with `?c=ny31-ig` or
  `?c=ny31-threads` to count each channel; without a code a visit counts as
  `ny31-web`.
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
- **Naver**: Naver Developers stopped issuing search API keys on 2026-07-31,
  so cafe search goes through **NAVER API HUB** on Naver Cloud Platform: in
  the console, Application Services → NAVER API HUB → Subscription
  (서비스 이용 신청) → Application 등록, pick 카페 under NAVER 검색, and copy
  the Client ID and Client Secret from [인증 정보]. Free for now; 25,000
  calls a day.

Both can also be pasted in the console: 홍보 대상 → [검색 키].

No redeploy is needed; the page shows which searches are on.

## Promo videos

Every morning at 04:30 in Korea, GitHub Actions (`.github/workflows/promo-video.yml`)
makes today's short vertical videos for Shorts, Reels and TikTok:

1. The promo agent writes today's scripts (`videoBriefs`): 2 to 4 short lines,
   the day's question and a caption, one scene per video in turn and one
   active outreach group per video.
2. The workflow renders each one from a hand-drawn scene in `promo/scenes`
   (dawn window, rainy bus window, paper boats, night lights, first snow,
   desk lamp, sunset sea, forest light): 1080x1920,
   18 seconds, its own short piece of music (a soft piano or music-box melody over a pad, written in code in `promo/music.mjs`, so there is nothing to license), ending on the app's name.
3. The files go to `photos/promo/videos/<id>/` in the photos bucket and the
   agent reviews them (`videoRendered`): Claude looks at three frames and the
   words and scores hook, warmth, clarity, fit and safety.

The score is out of 100: 20 for passing the renderer's checks (length, size,
sound, file size, no words off screen) and 80 from the review. Safety below 7
or clarity below 5 blocks a video whatever its score.

On the console, **홍보 영상** shows today's videos with their score. Approve one
for tonight at 9 (or a time you pick), skip it, or open the video, copy the
caption and post it yourself, then press **직접 올렸어요**. Each video has its
own link code, so clicks and sign-ups show per video and under *video* on
**유입 링크**. Videos not decided within 3 days expire.

To render by hand: **Actions → Promo videos → Run workflow** (choose how many).
Locally: `cd promo && npm ci && node render.mjs --template rain-window --data my.json`.

The render role (`saenggak-promo-render`) is created by the stack and trusts
only this repository's main branch. It can call the promo agent, upload under
`photos/promo/videos/` and read the stack's outputs; nothing else.

### Auto-posting (off until you turn it on)

In **홍보 영상 → 설정**, turn on *점수를 넘은 영상은 자동으로 올리기*, pick the
passing score (default 85), how many a day (default 1) and where to post. The
console asks once more before it turns on. From then on, a video that passes
with no blockers is approved for 9 PM on its own; the hourly publish job posts
it. Turning it off stops this at once; videos already approved stay scheduled
and can be moved back to review.

### Connecting the video accounts

All keys go into the same *SocialTokens* secret. A channel without its keys
is skipped; the console shows which are connected.

- **Instagram Reels and Threads**: the same `instagramUserId`/`instagramToken`
  and `threadsUserId`/`threadsToken` as above. Nothing more to add.
- **YouTube Shorts** and **TikTok** connect from the console: **홍보 영상 →
  계정 연결**. Each needs an app made once (below). Paste its id and secret,
  press **연결하기**, sign in as the account and allow uploads; the browser
  comes back to `/admin/connect/{youtube|tiktok}` and the console keeps the
  refresh token and shows the account's name. No token is copied by hand.
  **연결 끊기** forgets it. (Keys pasted into the secret by hand still work:
  `youtubeClientId`, `youtubeClientSecret`, `youtubeRefreshToken`,
  `tiktokClientKey`, `tiktokClientSecret`, `tiktokRefreshToken`.)

#### The YouTube app (Google Cloud)

1. Use the Google Cloud project made for Google sign-in (see SIGN_IN.md);
   no new project is needed. Enable **YouTube Data API v3** in it.
2. Leave the OAuth consent screen and the sign-in client as they are: the
   screen is already published (*In production*), which keeps the refresh
   token from expiring after 7 days. Don't add the YouTube scopes to it; the
   console asks for them at sign-in, and an unverified-scope warning (*Advanced
   → Go to 생각*) is fine for the owner's own channel.
3. **Credentials → Create credentials → OAuth client ID**: a *new* client,
   type **Web application**, and under *Authorized redirect URIs* add exactly
   the address the console shows (`https://saenggak.app/admin/connect/youtube`).
   Copy its client id and secret into the console.
4. When signing in, pick the **channel** (brand account) the videos go to;
   the console shows its title so a wrong pick is easy to see.
5. **Public uploads need Google's audit.** Videos uploaded through the API by
   a project that has not passed the *YouTube API Services audit* are locked
   as private. Apply with the *YouTube API Services – Audit and Quota
   Extension Form* (describe: the owner's own channel, one short a day,
   approved in an admin console). Until then, post approved videos by hand
   from 홍보 영상 (open the video, copy the caption, 직접 올렸어요).

#### The TikTok app (TikTok for Developers)

1. At developers.tiktok.com, sign in, create an app (organisation or
   individual), add **Login Kit** and **Content Posting API**, and the scopes
   `user.info.basic` and `video.upload`.
2. Under Login Kit → *Redirect URI* (Web), add exactly
   `https://saenggak.app/admin/connect/tiktok`. Fill in the app's icon, terms
   (`https://saenggak.app/terms.html`) and privacy
   (`https://saenggak.app/privacy.html`) links.
3. Before the app is approved, use its **Sandbox** and add the Saenggak
   TikTok account as a target user; submit the app for review when ready.
4. Copy the client key and secret into the console and press 연결하기.
5. Until TikTok audits the app, videos land in the account's TikTok inbox as
   drafts; finish posting them in the TikTok app. The agent saves the new
   refresh token TikTok hands back each time (it lasts a year when unused).

## Cost

The agent adds a few Lambda runs a day, a handful of short Claude calls and
one secret: about $5–10 a month in total at launch traffic. Videos add two
short review calls with images a day, about 10 minutes of GitHub Actions
(free for public repositories, within the free minutes otherwise) and a few
hundred MB of storage a month.
