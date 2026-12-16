# 팔로우 and 팔로우 예약

Approved by the owner on 2026-12-10. Mockups: `design/follow-reserve/` in the
project files.

## Who can follow

| Rule | Detail | Code |
| --- | --- | --- |
| 10 writing days, both sides | A follow needs **both** people to have written on 10 days (not in a row). The 10 days are the right to follow *and* to be followed. | `backend/src/rules/follow.ts` |
| What counts as a day | A day with at least one published post (`kind = 'post'`) by the server's clock. 퍼가기 lines do not count. | `writing_days`, `repository.writingDays` |
| Losing it | 3 filter-blocked posts in 30 days takes the right away and hides existing follows; another 10 writing days bring it back. Falling under 10 days by deleting a post locks it too, but is not a loss: the next writing day opens it again. The reader's own profile (`GET /me`) rechecks the right and sends `followDaysLeft`, with `daysToFollow` set to the total at which it opens. | `followUnlocked`, `follow_losses` |
| Blocks | No follow and no reservation across a block, either way. Blocking ends both. | `socialRepository.block` |

## 팔로우 예약 (reserving a follow)

Before both people have 10 days, the follow button does not sit greyed out. It
says **팔로우 예약** (with "· N일 남음" when the reader is the one short of
days) and reserves the follow instead.

1. **Why is shown under the profile**: "OO 님은 아직 쓴 날이 7일이에요. 10일이 되면
   바로 이어져요. 7/10", or the reader's own days when the reader is short.
2. **Tapping asks first** with a sheet: who is short, a progress bar, and
   "팔로우 예약하기". Reserving shows "예약했어요" on the button; tapping it again
   cancels.
3. **The writer sees only a count.** On their own "팔로우 열기" card:
   "N명이 내 팔로우를 기다리고 있어요". Never who, and never on anyone else's
   page. Follower counts are not shown until follow opens.
4. **It goes through by itself** on the day both sides can follow (checked each
   time either side publishes, deletes, or regains the right). The follow is
   stored with `reserved = true`.
5. **Both are told**, in the notifications tab and by push under the 팔로우
   setting:
   - the writer: "팔로우가 열렸어요. 기다리던 OO님 외 N명과 이어졌어요." (`reserved`)
   - the one who reserved: "OO님과 이어졌어요. 예약해 둔 팔로우가 시작됐어요." (`joined`)
6. **No expiry.** A reservation waits until both have 10 days, is cancelled, or
   a block ends it. Unfollowing also clears it.
7. Reserving when both can already follow simply follows.

## API

| Route | Result |
| --- | --- |
| `PUT /users/{id}/reserve` | `{following: true, reserved: false}` when it followed now, `{following: false, reserved: true}` when it waits; 403 `self` / `not_allowed` (block) |
| `DELETE /users/{id}/reserve` | Cancels. `DELETE /users/{id}/follow` also cancels. |
| `GET /users/{id}`, `GET /me` | `reservedByMe`; on the reader's own profile `waitingCount` |
| `GET /notifications?with=reserve` | Adds the `reserved` and `joined` kinds. Without it (apps before 1.0.7) the writer's side shows as a plain `follow` and the other side is left out, since older apps would show unknown kinds as 공감. |

Storage: `follow_reservations (follower_id, followee_id, created_at)` and
`follows.reserved`, migration `014_follow_reservations.sql`.
