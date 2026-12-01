import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_app/features/home/home_screen.dart';

/// 首页快捷入口的布局约束。
///
/// 背景（2026-12-01 真机截图反馈）：四宫格原本用 `childAspectRatio: 1.7`，
/// 在 393dp 宽的机器上算出来只有约 103dp 高，而内容需要
/// 「40 图标 + 标题 14 + 间距 4 + 副标题 12 + 上下 padding 24」≈ 103dp，
/// 于是 `spaceBetween` 把三段挤在一起、副标题贴到卡片底边，看起来像排版坏了。
///
/// 改成固定 `mainAxisExtent` 后，这里把「两种常见屏宽都不溢出」钉死 ——
/// 以后再调字号或图标尺寸，先让这条用例红，而不是等老师截图报过来。
void main() {
  Future<void> pumpGrid(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Column(children: <Widget>[ShortcutGrid()]),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  group('快捷入口布局', () {
    // 360dp = 常见国产安卓（也算窄屏边界）；393dp = Pixel / 多数 6.1 寸机。
    for (final double width in <double>[360, 393]) {
      testWidgets('${width.toInt()}dp 宽下四宫格不溢出', (WidgetTester tester) async {
        await pumpGrid(tester, width);

        // RenderFlex overflow 在测试里是以 FlutterError 报出来的，
        // takeException() 为 null 才说明真的没挤爆。
        expect(
          tester.takeException(),
          isNull,
          reason: '${width.toInt()}dp 宽下快捷入口卡片内容溢出',
        );
      });
    }

    testWidgets('四个入口的标题与副标题都完整渲染', (WidgetTester tester) async {
      await pumpGrid(tester, 393);

      const List<String> titles = <String>[
        '听障儿童录入',
        '孤独症儿童录入',
        '教学游戏',
        '课表',
      ];
      const List<String> subtitles = <String>[
        '首次评估 / 听能记录',
        '评测 / IEP / 月计划',
        '听觉 · 发音 · 认知',
        '今日课程安排',
      ];

      for (final String t in titles) {
        expect(find.text(t), findsOneWidget, reason: '缺少入口标题：$t');
      }
      for (final String s in subtitles) {
        expect(find.text(s), findsOneWidget, reason: '缺少入口副标题：$s');
      }
    });

    testWidgets('卡片高度足够容纳内容（不被 spaceBetween 压扁）', (WidgetTester tester) async {
      await pumpGrid(tester, 393);

      // 取任意一张卡片的实际高度，确认它大于「图标 40 + 两行文字 ≈ 79 + padding 24」。
      // 高度若被压到 103 以下，说明 mainAxisExtent 又被改回比例值了。
      final Finder card = find.ancestor(
        of: find.text('听障儿童录入'),
        matching: find.byType(Container),
      );
      expect(card, findsWidgets);
      final double cardHeight = tester.getSize(card.first).height;
      expect(
        cardHeight,
        greaterThanOrEqualTo(110),
        reason: '卡片实际高度 $cardHeight，装不下图标 + 两行文字',
      );
    });
  });
}
