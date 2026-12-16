import 'package:flutter/material.dart';

import '../utils/responsive_helper.dart';

/// Membungkus isi halaman agar tetap di tengah dan tidak melebar berlebihan
/// di tablet atau layar lanskap.
class ResponsiveContent extends StatelessWidget {
  final Widget child;
  final double? maxWidth;
  final EdgeInsetsGeometry? padding;
  final bool scrollable;

  const ResponsiveContent({
    super.key,
    required this.child,
    this.maxWidth,
    this.padding,
    this.scrollable = false,
  });

  @override
  Widget build(BuildContext context) {
    final limit = maxWidth ?? ResponsiveHelper.maxContentWidth(context);
    final content = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: limit),
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );

    return Align(
      alignment: Alignment.topCenter,
      child: content,
    );
  }
}
