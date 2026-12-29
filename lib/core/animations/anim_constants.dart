import 'package:flutter/animation.dart';

/// ReadFlow 统一动效常量定义（对应技术方案第 6 节动效规格）。
abstract final class AnimConstants {
  // 1. 共享元素转场与页面路由
  static const Duration routeTransitionDuration = Duration(milliseconds: 320);
  static const Duration routeReverseTransitionDuration = Duration(
    milliseconds: 280,
  );
  static const Curve routeTransitionCurve = Cubic(0.22, 1.0, 0.36, 1.0);

  // 2. 手势跟手右滑返回与物理弹簧回弹
  static const SpringDescription dragCancelSpring = SpringDescription(
    mass: 1,
    stiffness: 320,
    damping: 28,
  );
  static const double dragDismissProgressThreshold = 0.30;
  static const double dragDismissVelocityThreshold = 800.0;
  static const double dragMaxTranslateFactor = 0.65;
  static const double dragMinScale = 0.88;
  static const double dragMaxRadius = 24.0;
  static const double dragMaxScrimOpacity = 0.42;
  static const double underlyingParallaxMinScale = 0.96;

  // 3. 内容入场动效（列表 Stagger 与正文首屏）
  static const Duration staggerStepDelay = Duration(milliseconds: 45);
  static const Duration staggerItemDuration = Duration(milliseconds: 280);
  static const int staggerMaxFirstScreenCount = 6;
  static const double staggerTranslateY = 18.0;
  static const Interval articleBodyEnterInterval = Interval(
    0.35,
    1.0,
    curve: Curves.easeOutCubic,
  );
  static const double articleBodyEnterTranslateY = 20.0;

  // 4. 状态与进度动效（圆环/进度条插值与读完庆祝）
  static const Duration progressDuration = Duration(milliseconds: 240);
  static const Curve progressCurve = Curves.easeOutCubic;
  static const Duration celebrationTotalDuration = Duration(milliseconds: 1200);
  static const Interval celebrationCardInterval = Interval(
    0.0,
    0.35,
    curve: Curves.easeOutBack,
  );
  static const Interval celebrationCheckInterval = Interval(
    0.15,
    0.65,
    curve: Curves.easeOutCubic,
  );
  static const Interval celebrationConfettiInterval = Interval(
    0.25,
    1.0,
    curve: Curves.easeOut,
  );

  // 5. 微交互反馈（收藏弹跳、Tab 滑动与骨架屏 Shimmer）
  static const Duration bookmarkBounceDuration = Duration(milliseconds: 340);
  static const List<double> bookmarkBounceScales = <double>[
    1.0,
    0.78,
    1.24,
    0.96,
    1.0,
  ];
  static const Duration tabIndicatorDuration = Duration(milliseconds: 260);
  static const Curve tabIndicatorCurve = Cubic(0.2, 0.9, 0.2, 1.0);
  static const Duration shimmerPeriod = Duration(milliseconds: 1400);
}
