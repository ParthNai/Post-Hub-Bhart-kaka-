import 'package:flutter_test/flutter_test.dart';
import 'package:panchayat_post/features/festivals/data/services/festival_service.dart';
import 'package:panchayat_post/features/festivals/domain/models/festival_item.dart';

void main() {
  test('parses backend day-month-two-digit-year dates', () {
    expect(
      FestivalService.parseFestivalDay('11-12-26'),
      DateTime(2026, 12, 11),
    );
  });

  test('recognizes today when displayDate uses dd-MM-yy', () {
    final today = DateTime.now();
    final displayDate =
        '${today.day.toString().padLeft(2, '0')}-'
        '${today.month.toString().padLeft(2, '0')}-'
        '${(today.year % 100).toString().padLeft(2, '0')}';
    final festival = FestivalItem(
      id: 'todays-festival',
      name: 'Today',
      nameGu: 'Today',
      nameHi: 'Today',
      dateDisplay: displayDate,
      category: 'cultural',
      categoryName: 'Cultural',
      imageAsset: '',
    );

    expect(festival.isToday, isTrue);
  });
}
