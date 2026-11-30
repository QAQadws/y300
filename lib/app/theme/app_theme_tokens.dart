import 'package:flutter/material.dart';

/// Y300 全局主题的稳定色值入口。
final class AppThemeTokens {
  const AppThemeTokens._();

  static const Color seedColor = Color(0xFF8A5A2B);
  static const Color appBarBackground = Color(0xFF531104);
  static const Color appBarForeground = Color(0xFFF8F8E1);
  static const Color scaffoldBackground = Color(0xFFF8F8E1);
  static const Color forumWebviewSectionBackground = Color(0xFFFEF2DB);
  static const Color navigationBarBackground = Color(0xFFFDE6B9);
}

/// Y300 全局圆角梯度常量（论坛首页保持其 8px 原版移动端网页特调）。
final class AppRadiusTokens {
  const AppRadiusTokens._();

  /// 封面角标、微型徽章。
  static const double micro = 6;

  /// 统计小标、轻量悬浮提示。
  static const double compact = 8;

  /// Chip、TextButton、分页小按钮等紧凑控件。
  static const double control = 10;

  /// 标准按钮、分段按钮、输入框、弹出菜单、SnackBar 与内容列表卡片。
  static const double standard = 12;

  /// 全局卡片、设置分组大卡、资料卡片与消息气泡/输入坞。
  static const double container = 16;

  /// 对话框。
  static const double dialog = 20;

  /// 底部弹出面板顶角。
  static const double sheetTop = 24;
}
