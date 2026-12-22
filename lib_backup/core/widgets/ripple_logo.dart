import 'package:material_ui/material_ui.dart';

/// The Ripple mark: dot + two rings on a violet squircle.
class RippleLogo extends StatelessWidget {
  const RippleLogo({super.key, this.size = 120});
  final double size;

  @override
  Widget build(BuildContext context) {
    Widget ring(double d, double width, double alpha) => Container(
      width: size * d,
      height: size * d,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: Colors.white.withValues(alpha: alpha),
          width: size * width,
        ),
      ),
    );

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.224),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF9A8BFF), Color(0xFF5B47E0)],
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x553C2878),
            blurRadius: 30,
            offset: Offset(0, 16),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          ring(0.68, 0.03, 0.42),
          ring(0.42, 0.042, 1),
          Container(
            width: size * 0.15,
            height: size * 0.15,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}
