import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'skin.dart';

String commas(int n) => n.toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');

/// The one button shape in the app.
class Pill extends StatelessWidget {
  const Pill(this.label,
      {super.key, this.onTap, this.strong = false, this.detail, this.height = 54, this.expand = true});
  final String label;
  final String? detail;
  final VoidCallback? onTap;
  final bool strong, expand;
  final double height;

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    final ink = strong ? s.onAccent : s.text;
    final body = Opacity(
      opacity: onTap == null ? .4 : 1,
      child: Material(
        color: strong ? s.accent : s.raised,
        borderRadius: BorderRadius.circular(s.radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: BoxConstraints(minHeight: height),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            alignment: expand ? Alignment.center : null,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: ink, fontWeight: FontWeight.w700, fontSize: 15)),
                if (detail != null)
                  Text(detail!,
                      maxLines: 1,
                      style: s.number.copyWith(
                          color: ink.withValues(alpha: .75), fontSize: 12.5)),
              ],
            ),
          ),
        ),
      ),
    );
    return expand ? body : IntrinsicWidth(child: body);
  }
}

class Tag extends StatelessWidget {
  const Tag(this.label,
      {super.key, required this.on, required this.onTap, this.font});
  final String label;

  /// Shows the label in a font of its own.
  final String? font;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    return Semantics(
      selected: on,
      button: true,
      child: Material(
        color: on ? s.accent : Colors.transparent,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(s.radius),
            side: BorderSide(color: on ? s.accent : s.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Text(label,
                style: TextStyle(
                    fontFamily: font,
                    color: on ? s.onAccent : s.text,
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5)),
          ),
        ),
      ),
    );
  }
}

void say(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// A page of settings, never wider than is comfortable to read.
class PageColumn extends StatelessWidget {
  const PageColumn(this.children, {super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => ListView(
          padding: EdgeInsets.fromLTRB(max(20, (box.maxWidth - 560) / 2), 4,
              max(20, (box.maxWidth - 560) / 2), 40),
          children: children,
        ),
      );
}

/// One line of a menu: an icon, what it does, and where it goes.
class MenuLine extends StatelessWidget {
  const MenuLine(this.icon, this.label, this.onTap, {super.key, this.strong = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool strong;
  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(s.radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
          child: Row(children: [
            Icon(icon, size: 22, color: strong ? s.accent : s.dim),
            const SizedBox(width: 16),
            Expanded(
                child: Text(label,
                    style: TextStyle(
                        fontSize: 16,
                        color: strong ? s.accent : s.text,
                        fontWeight: FontWeight.w600))),
          ]),
        ),
      ),
    );
  }
}
