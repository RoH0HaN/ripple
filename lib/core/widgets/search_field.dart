import 'package:material_ui/material_ui.dart';

import '../theme/ripple_colors.dart';
import 'ripple_icons.dart';

/// iOS search field: a flat rounded field (iOS draws these plain, not as
/// glass), with a clear (x) button while there's text. Flat = it costs
/// nothing while the page scrolls.
class RippleSearchField extends StatelessWidget {
  const RippleSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
    required this.hint,
    this.autofocus = false,
  });
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final String hint;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    return Container(
      height: 44,
      decoration: BoxDecoration(
        color: c.glass,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: c.glassEdge),
      ),
      child: Row(
        children: [
          const SizedBox(width: 14),
          RippleIcon(
            RippleIcons.search,
            size: 18,
            color: c.textPrimary.withValues(alpha: 0.7),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              autofocus: autofocus,
              style: t.bodyLarge,
              cursorColor: c.accent,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: hint,
                hintStyle: t.bodyLarge?.copyWith(
                  color: c.textPrimary.withValues(alpha: 0.55),
                ),
              ),
            ),
          ),
          ValueListenableBuilder(
            valueListenable: controller,
            builder: (context, value, clear) =>
                value.text.isEmpty ? const SizedBox(width: 14) : clear!,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                controller.clear();
                onChanged('');
              },
              child: SizedBox(
                width: 40,
                height: 44,
                child: Center(
                  child: RippleIcon(
                    RippleIcons.close,
                    size: 16,
                    color: c.textSecondary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
