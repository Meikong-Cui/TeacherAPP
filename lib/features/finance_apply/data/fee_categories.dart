/// 费用报销的两级分类（大分类 → 小分类）。
///
/// 2026-12-10 按用户提供的《费用报销明细》表改造：原来 8 个平铺选项
/// （办公用品采购 / 后勤物品采购 / …）不好归类，改为先选大分类、再选小分类。
///
/// 提交时把两级拼成一个字符串写入 `feeType`（如「日常公用经费 / 办公费」）：
/// 后端 `fee_type` 是 VARCHAR(40)，最长组合也只有 13 个汉字，不需要改表。
/// 旧单据里的 8 类字符串仍可正常显示，只是不再作为新建选项。
class FeeCategory {
  final String name;
  final List<String> items;

  const FeeCategory(this.name, this.items);
}

const List<FeeCategory> kPaymentFeeCategories = <FeeCategory>[
  FeeCategory('日常公用经费', <String>[
    '办公费', '水费', '电费', '网费', '邮寄费', '差旅费',
    '培训费', '维修费', '租赁费', '招待费', '校车油耗', '校车维修',
  ]),
  FeeCategory('教学业务费用', <String>[
    '教学用品', '教学玩具', '环创材料', '绘本图书', '文体活动', '卫生保健', '被服用品',
  ]),
  FeeCategory('人员经费', <String>['职工工资', '社保费', '公积金']),
  FeeCategory('食堂费用', <String>['米、面、粮油', '果、蔬', '肉、蛋、奶', '调料', '餐具用品']),
  FeeCategory('后勤经费', <String>['卫生清洁用品']),
  FeeCategory('往来款项', <String>['往来借款']),
  FeeCategory('往来结算', <String>['幼儿退费']),
];

/// 把两级选择拼成落库值，保持单一口径，避免各处拼接不一致。
String? joinFeeType(String? category, String? item) {
  if (category == null || category.isEmpty || item == null || item.isEmpty) return null;
  return '$category / $item';
}
