import 'package:flutter_test/flutter_test.dart';
import 'package:saenggak/core/post_pages.dart';

void main() {
  const short = '퇴근길에 하늘이 유난히 낮았다. 오늘 하루가 나를 조금 눌러놓은 것 같은데, 그래도 집에 가는 길은 늘 조금 가볍다.';
  const long =
      '아침에 창문을 열었더니 공기가 달라져 있었다. 어제까지는 분명 여름 끝자락이었는데 오늘은 가을이 먼저 와서 기다리고 있었다. '
      '계절은 늘 이렇게 예고 없이 바뀐다. 사람 마음도 그런 것 같다. 어느 날 문득 괜찮아져 있고, 어느 날 문득 다시 흔들린다. '
      '그래서 오늘은 그냥 흔들리는 대로 두기로 했다. 바람이 부는 쪽으로 조금 걸어보는 것도 나쁘지 않으니까.';

  test('keeps a short post as one page', () {
    expect(PostPages.isLong(short), isFalse);
    expect(PostPages.split(short), [short]);
  });

  test('splits a long post at the sentence end nearest the middle', () {
    expect(PostPages.isLong(long), isTrue);
    final pages = PostPages.split(long);
    expect(pages, hasLength(2));
    expect(pages.join(' '), long);
    expect(pages.first, endsWith('같다.'));
    expect(pages.last, startsWith('어느 날'));
  });

  test('prefers a paragraph break', () {
    const text =
        '첫 문단은 조금 짧게 시작한다. 그래도 뭔가 할 말은 있다. 하나 둘 셋 넷.\n\n'
        '둘째 문단은 길게 이어진다. 오늘 있었던 일을 차근차근 적어 본다. 아침, 점심, 저녁, 그리고 밤까지. 생각이 많은 하루였다. 내일은 조금 덜 생각하고 싶다. 그래도 이렇게 적어두니 마음이 한결 가볍다.';
    final pages = PostPages.split(text);
    expect(pages, hasLength(2));
    expect(pages.first, endsWith('넷.'));
    expect(pages.last, startsWith('둘째 문단'));
  });

  test('a post with many short lines is long too', () {
    const text = '하나\n둘\n셋\n넷\n다섯\n여섯\n일곱\n여덟';
    final pages = PostPages.split(text);
    expect(pages, hasLength(2));
    expect(pages.first.split('\n').length, 4);
  });
}
