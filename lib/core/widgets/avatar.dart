import 'package:material_ui/material_ui.dart';

import '../theme/ripple_colors.dart';

/// Round profile photo, or the first letter on an accent circle.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, this.photo, this.size = 48});
  final String name;
  final String? photo;
  final double size;

  @override
  Widget build(BuildContext context) {
    final letter = ColoredBox(
      color: context.colors.accent,
      child: Center(
        child: Text(
          name.isEmpty ? '?' : name.characters.first.toUpperCase(),
          style: TextStyle(
            color: Colors.white,
            fontSize: size * 0.42,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );

    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: photo == null
            ? letter
            : Image.network(
                photo!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => letter,
              ),
      ),
    );
  }
}
