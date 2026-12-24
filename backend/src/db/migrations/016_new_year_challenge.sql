-- "31일 한 줄 쓰기": the January 2027 writing challenge (/challenge).

-- Link codes, so the console shows which channel brought people.
INSERT INTO link_codes (code, channel, label) VALUES
  ('ny31-web', 'web', '31일 한 줄 쓰기: 안내 페이지'),
  ('ny31-ig', 'instagram', '31일 한 줄 쓰기: 인스타그램'),
  ('ny31-threads', 'threads', '31일 한 줄 쓰기: 스레드');

-- One question a day. The page and the app both read this table, so a change
-- on the console (오늘의 질문) shows in both. These replace whatever
-- those days had, approved ones too (the owner's choice, 2026-12-24), so the
-- cards, the page and the app say the same.
INSERT INTO daily_questions (day, text_ko, text_en, status) VALUES
  ('2027-01-01', '올해 첫날, 가장 먼저 떠오른 생각은?', 'What was your first thought this year?', 'approved'),
  ('2027-01-02', '작년의 나에게 고마운 일 하나는?', 'What is one thing you would thank last year''s you for?', 'approved'),
  ('2027-01-03', '요즘 나를 웃게 한 작은 일은?', 'What small thing made you smile lately?', 'approved'),
  ('2027-01-04', '새해 첫 월요일, 오늘 아침은 어땠나요?', 'How was the first Monday morning of the year?', 'approved'),
  ('2027-01-05', '오늘 창밖에는 무엇이 보였나요?', 'What did you see out the window today?', 'approved'),
  ('2027-01-06', '자주 다니는 길에서 좋아하는 곳은?', 'What spot do you like on a road you often take?', 'approved'),
  ('2027-01-07', '이번 한 주, 가장 기억에 남은 장면은?', 'Which moment stayed with you this week?', 'approved'),
  ('2027-01-08', '요즘 자꾸 듣게 되는 노래는?', 'What song do you keep going back to?', 'approved'),
  ('2027-01-09', '겨울이 되면 생각나는 음식은?', 'What food does winter bring to mind?', 'approved'),
  ('2027-01-10', '열흘 전의 나에게 한마디 한다면?', 'What would you say to yourself ten days ago?', 'approved'),
  ('2027-01-11', '최근에 들은 따뜻한 말은?', 'What kind words did you hear recently?', 'approved'),
  ('2027-01-12', '버리지 못하고 간직한 물건은?', 'What have you kept because you could not throw it away?', 'approved'),
  ('2027-01-13', '요즘 조금 잘하게 된 일은?', 'What have you gotten a little better at?', 'approved'),
  ('2027-01-14', '어릴 때 좋아하던 놀이는?', 'What did you love to play as a child?', 'approved'),
  ('2027-01-15', '올해 다시 만나고 싶은 사람은?', 'Who would you like to see again this year?', 'approved'),
  ('2027-01-16', '토요일 오후를 마음대로 쓴다면?', 'How would you spend a free Saturday afternoon?', 'approved'),
  ('2027-01-17', '혼자 있을 때 가장 편한 장소는?', 'Where are you most at ease on your own?', 'approved'),
  ('2027-01-18', '오늘 하루를 색으로 말한다면?', 'If today were a color, what would it be?', 'approved'),
  ('2027-01-19', '최근에 마음을 바꾼 일이 있나요?', 'Have you changed your mind about something lately?', 'approved'),
  ('2027-01-20', '아직 고맙다고 말하지 못한 사람은?', 'Who have you not thanked yet?', 'approved'),
  ('2027-01-21', '요즘 가장 자주 하는 생각은?', 'What do you think about most these days?', 'approved'),
  ('2027-01-22', '나만 아는 작은 즐거움은?', 'What small pleasure is yours alone?', 'approved'),
  ('2027-01-23', '다시 읽거나 보고 싶은 작품은?', 'What would you like to read or watch again?', 'approved'),
  ('2027-01-24', '오늘 들은 소리 중 기억나는 것은?', 'Which sound do you remember from today?', 'approved'),
  ('2027-01-25', '그땐 실수였지만 지금은 웃을 수 있는 일은?', 'Which old mistake can you laugh about now?', 'approved'),
  ('2027-01-26', '겨울 냄새 하면 떠오르는 기억은?', 'What memory does the smell of winter bring back?', 'approved'),
  ('2027-01-27', '요즘 천천히 하고 싶은 일은?', 'What would you like to do more slowly?', 'approved'),
  ('2027-01-28', '가까운 사람은 나를 어떤 사람이라고 할까요?', 'How would someone close to you describe you?', 'approved'),
  ('2027-01-29', '이번 달에 새로 알게 된 것은?', 'What did you learn this month?', 'approved'),
  ('2027-01-30', '한 달 전과 달라진 점이 있다면?', 'What has changed since a month ago?', 'approved'),
  ('2027-01-31', '1월을 짧은 글로 남긴다면?', 'How would you put January into a few words?', 'approved')
ON CONFLICT (day) DO UPDATE SET text_ko = EXCLUDED.text_ko, text_en = EXCLUDED.text_en, status = 'approved';
