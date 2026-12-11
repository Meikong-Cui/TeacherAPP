import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_app/features/finance_apply/data/fee_categories.dart';

void main() {
  test('两级分类与用户提供的《费用报销明细》一致', () {
    expect(
      kPaymentFeeCategories.map((FeeCategory c) => c.name).toList(),
      <String>[
        '日常公用经费', '教学业务费用', '人员经费',
        '食堂费用', '后勤经费', '往来款项', '往来结算',
      ],
    );
    final Map<String, List<String>> table = <String, List<String>>{
      for (final FeeCategory c in kPaymentFeeCategories) c.name: c.items,
    };
    expect(table['日常公用经费'], <String>[
      '办公费', '水费', '电费', '网费', '邮寄费', '差旅费',
      '培训费', '维修费', '租赁费', '招待费', '校车油耗', '校车维修',
    ]);
    expect(table['食堂费用'], <String>['米、面、粮油', '果、蔬', '肉、蛋、奶', '调料', '餐具用品']);
    expect(table['往来结算'], <String>['幼儿退费']);
  });

  test('每个大分类至少一个小分类且组内不重复', () {
    for (final FeeCategory c in kPaymentFeeCategories) {
      expect(c.items.isNotEmpty, true, reason: '${c.name} 不能没有小分类');
      expect(c.items.toSet().length, c.items.length, reason: '${c.name} 小分类重复');
    }
  });

  test('落库值拼接两级，且不超过后端 fee_type VARCHAR(40)', () {
    for (final FeeCategory c in kPaymentFeeCategories) {
      for (final String item in c.items) {
        final String? value = joinFeeType(c.name, item);
        expect(value, isNotNull);
        expect(value, '${c.name} / $item');
        expect(value!.length, lessThanOrEqualTo(40));
      }
    }
  });

  test('缺任一级时不生成落库值，避免提交半截分类', () {
    expect(joinFeeType(null, '办公费'), isNull);
    expect(joinFeeType('日常公用经费', null), isNull);
    expect(joinFeeType('', '办公费'), isNull);
    expect(joinFeeType('日常公用经费', ''), isNull);
  });
}
