import 'package:material_ui/material_ui.dart';

/// The in-app brand mark, rendered from the launcher icon.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, required this.size, this.borderRadius});

  static const String assetPath = 'assets/icon/rofin_icon.png';

  final double size;
  final double? borderRadius;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius ?? size * 0.28),
      child: Image.asset(
        assetPath,
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        excludeFromSemantics: true,
      ),
    );
  }
}
