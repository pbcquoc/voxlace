import 'package:flutter_test/flutter_test.dart';
import 'package:voxlace/services/text.dart';

void main() {
  test('numbers as Vietnamese words', () {
    expect(numberVariants('nam 400'), ['nam bon tram']);
    expect(numberVariants('105'), ['mot tram le nam', 'mot tram linh nam']);
    expect(numberVariants('15'), ['muoi lam']);
    expect(numberVariants('24'), ['hai muoi tu', 'hai muoi bon']);
    expect(numberVariants('1100'), ['mot nghin mot tram', 'mot ngan mot tram']);
    expect(numberVariants('2.005'), [
      'hai nghin khong tram le nam',
      'hai nghin khong tram linh nam',
      'hai ngan khong tram le nam',
      'hai ngan khong tram linh nam',
    ]);
    expect(numberVariants('3000000'), ['ba trieu']);
    expect(numberVariants('ngay ban giao'), isEmpty);
    expect(numberVariants('6 inch'), ['sau inch']);
  });
}
