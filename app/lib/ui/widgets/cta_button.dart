/// The primary button of the design system (contract §7, `.cta`) and the
/// shared focus ring (contract §6).
///
/// The primary button is the only *pure black* control of the app: 58px tall,
/// a 999px pill, the `--cta` fill and a white display 700/18 label.  On hover
/// the fill becomes `--cta-hover`, the button moves up 1px and the shadow gets
/// deeper; while it is pressed the fill becomes `--cta-active` and the button
/// is scaled to 0.99.
///
/// [DsFocusRing] is the focus ring of the system (3px vermilion, 2px gap).
/// It lives in this file because the contract asks **every** focusable element
/// to carry it: the widgets of this wave use it and the screen wave (B2/B3)
/// should import it from here instead of writing a second one.
library;

import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// The focus ring of the design system (contract §6).
///
/// The ring is a 3px vermilion outline with a 2px gap around the widget.  It
/// is drawn **outside** the widget, so showing it never moves the layout.
///
/// Flutter has no `:focus-visible` selector: the ring appears whenever the
/// widget (or one of its descendants) owns the primary focus, which on a
/// touch device also happens after a tap.
class DsFocusRing extends StatefulWidget {
  /// The widget the ring is drawn around.
  final Widget child;

  /// The radius of the widget (the ring follows it).
  final double radius;

  /// Creates a [DsFocusRing].
  const DsFocusRing({super.key, required this.child, this.radius = 0});

  @override
  State<DsFocusRing> createState() => _DsFocusRingState();
}

class _DsFocusRingState extends State<DsFocusRing> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      // The ring only observes the focus of its descendants.
      skipTraversal: true,
      canRequestFocus: false,
      onFocusChange: (bool value) {
        if (value != _focused) setState(() => _focused = value);
      },
      child: CustomPaint(
        foregroundPainter: _DsFocusRingPainter(
          focused: _focused,
          radius: widget.radius,
        ),
        child: widget.child,
      ),
    );
  }
}

class _DsFocusRingPainter extends CustomPainter {
  const _DsFocusRingPainter({required this.focused, required this.radius});

  final bool focused;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    if (!focused) return;
    final RRect ring = RRect.fromRectAndRadius(
      (Offset.zero & size).inflate(DsFocus.offset),
      Radius.circular(radius + DsFocus.offset),
    );
    canvas.drawRRect(
      ring,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = DsFocus.width
        ..color = DsFocus.color,
    );
  }

  @override
  bool shouldRepaint(_DsFocusRingPainter oldDelegate) {
    return oldDelegate.focused != focused || oldDelegate.radius != radius;
  }
}

/// The primary button of the contract (`.cta`).
///
/// It replaces a `FilledButton` wherever the design system asks for the
/// primary action: 58px tall, a 999px pill, a black fill and a white display
/// 700/18 label — with the hover, active and focus states of contract §6.
class CtaButton extends StatefulWidget {
  /// The label of the button.
  final String label;

  /// Called when the button is tapped (`null` disables the button).
  final VoidCallback? onPressed;

  /// An optional leading icon (a Material icon, never an emoji).
  final IconData? icon;

  /// Whether the button fills the width of its parent.
  final bool expanded;

  /// Creates a [CtaButton].
  const CtaButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.expanded = true,
  });

  @override
  State<CtaButton> createState() => _CtaButtonState();
}

class _CtaButtonState extends State<CtaButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final bool enabled = widget.onPressed != null;
    final Color fill = !enabled
        ? DsColors.surfaceSunk
        : _pressed
            ? DsColors.ctaActive
            : _hovered
                ? DsColors.ctaHover
                : DsColors.cta;

    return DsFocusRing(
      radius: DsRadii.pill,
      child: AnimatedScale(
        scale: _pressed ? 0.99 : 1,
        duration: DsMotion.enter,
        curve: DsMotion.curve,
        child: AnimatedContainer(
          duration: DsMotion.enter,
          curve: DsMotion.curve,
          // The hover lifts the button by 1px (contract §6).
          transform: Matrix4.translationValues(0, _hovered && !_pressed ? -1 : 0, 0),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(DsRadii.pill),
            boxShadow: enabled
                ? (_hovered && !_pressed ? DsShadows.float : DsShadows.card)
                : const <BoxShadow>[],
          ),
          child: TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: fill),
            duration: DsMotion.enter,
            curve: DsMotion.curve,
            builder: (BuildContext context, Color? color, Widget? child) {
              return Material(
                color: color,
                borderRadius: BorderRadius.circular(DsRadii.pill),
                clipBehavior: Clip.antiAlias,
                child: child,
              );
            },
            child: InkWell(
              onTap: widget.onPressed,
              onHover: (bool value) {
                if (value != _hovered) setState(() => _hovered = value);
              },
              onHighlightChanged: (bool value) {
                if (value != _pressed) setState(() => _pressed = value);
              },
              borderRadius: BorderRadius.circular(DsRadii.pill),
              splashColor: DsColors.onWhite.withValues(alpha: 0.12),
              highlightColor: Colors.transparent,
              child: SizedBox(
                height: DsButtons.primaryHeight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Row(
                    mainAxisSize: widget.expanded ? MainAxisSize.max : MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      if (widget.icon != null) ...<Widget>[
                        Icon(
                          widget.icon,
                          size: 18,
                          color: enabled ? DsColors.onWhite : DsColors.muted,
                        ),
                        const SizedBox(width: 8),
                      ],
                      Text(
                        widget.label,
                        style: DsType.ctaLabel.copyWith(
                          color: enabled ? DsColors.onWhite : DsColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
