import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Building blocks of the ledger look: serif section heads, ruled rows,
/// the wax seal and the self-drawing signature line.

class SectionHead extends StatelessWidget {
  final String text;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  const SectionHead(this.text, {super.key, this.trailing, this.padding = const EdgeInsets.only(top: 28, bottom: 6)});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(child: Text(text, style: Theme.of(context).textTheme.titleLarge)),
          ?trailing,
        ],
      ),
    );
  }
}

/// Small monospace caps, for dates, counts and reference numbers.
class MonoLabel extends StatelessWidget {
  final String text;
  final Color? color;
  final double size;

  const MonoLabel(this.text, {super.key, this.color, this.size = 12});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontFamily: AppFonts.mono,
        fontSize: size,
        letterSpacing: 0.4,
        color: color ?? context.ledger.muted,
        fontFeatures: AppFonts.tabular,
      ),
    );
  }
}

/// A ruled ledger row: optional left column (a date), a title with an
/// optional note under it, and a right-hand value.
class LedgerRow extends StatelessWidget {
  final Widget? lead;
  final double leadWidth;
  final String title;
  final String? note;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showChevron;
  final bool topRule;
  final TextStyle? titleStyle;
  final int noteMaxLines;

  const LedgerRow({
    super.key,
    this.lead,
    this.leadWidth = 64,
    required this.title,
    this.note,
    this.trailing,
    this.onTap,
    this.showChevron = false,
    this.topRule = false,
    this.titleStyle,
    this.noteMaxLines = 2,
  });

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final side = BorderSide(color: l.rule);
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          border: Border(bottom: side, top: topRule ? side : BorderSide.none),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (lead != null) SizedBox(width: leadWidth, child: lead),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: titleStyle ?? TextStyle(fontSize: 15, color: l.ink),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (note != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      note!,
                      style: TextStyle(fontSize: 13, color: l.muted),
                      maxLines: noteMaxLines,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 12), trailing!],
            if (showChevron) ...[const SizedBox(width: 8), Icon(Icons.chevron_right, size: 18, color: l.muted)],
          ],
        ),
      ),
    );
  }
}

/// Outlined circle with a serif initial; used for people.
class Monogram extends StatelessWidget {
  final String name;
  final double size;

  const Monogram(this.name, {super.key, this.size = 36});

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final initial = name.trim().isEmpty ? '·' : name.trim()[0].toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: l.ruleStrong),
      ),
      child: Text(
        initial,
        style: TextStyle(fontFamily: AppFonts.serif, fontSize: size * 0.45, color: l.ink, height: 1),
      ),
    );
  }
}

/// Thin progress ring; [progress] 0..1 of the check-in window used.
class SealRing extends StatelessWidget {
  final double progress;
  final double size;
  final Color? color;

  const SealRing({super.key, required this.progress, this.size = 36, this.color});

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    return SizedBox(
      width: size,
      height: size,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: progress.clamp(0, 1)),
        duration: AppMotion.of(context, AppMotion.slow),
        curve: AppMotion.ease,
        builder: (_, v, _) => CustomPaint(painter: _RingPainter(v, l.rule, color ?? l.wax)),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double v;
  final Color track;
  final Color fill;
  _RingPainter(this.v, this.track, this.fill);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.085;
    final rect = Offset.zero & size;
    final r = rect.deflate(stroke / 2);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(r, 0, math.pi * 2, false, p..color = track);
    if (v > 0) canvas.drawArc(r, -math.pi / 2, math.pi * 2 * v, false, p..color = fill);
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.v != v || o.fill != fill || o.track != track;
}

/// The wax seal: the one red object in the app. Pressing it presses in,
/// then springs back. Used for the dead man's switch check-in.
class WaxSeal extends StatefulWidget {
  final String initial;
  final String label;
  final double size;
  final VoidCallback? onPressed;
  final bool busy;

  const WaxSeal({super.key, required this.initial, this.label = "I'M HERE", this.size = 168, this.onPressed, this.busy = false});

  @override
  State<WaxSeal> createState() => _WaxSealState();
}

class _WaxSealState extends State<WaxSeal> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final s = widget.size;
    final enabled = widget.onPressed != null && !widget.busy;
    final edge = Color.alphaBlend(Colors.black.withAlpha(30), l.wax);
    return Semantics(
      button: true,
      enabled: enabled,
      label: 'Check in now',
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: () => setState(() => _down = false),
        onTapUp: enabled
            ? (_) {
                setState(() => _down = false);
                widget.onPressed!();
              }
            : null,
        child: AnimatedScale(
          scale: _down ? 0.95 : 1,
          duration: AppMotion.of(context, AppMotion.fast),
          curve: AppMotion.ease,
          child: Opacity(
            opacity: widget.onPressed == null ? 0.45 : 1,
            child: Container(
              width: s,
              height: s,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: l.wax,
                border: Border.all(color: edge, width: s * 0.05),
                boxShadow: [BoxShadow(color: l.wax.withAlpha(60), blurRadius: 24, offset: const Offset(0, 10))],
              ),
              child: Container(
                margin: EdgeInsets.all(s * 0.012),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFFF4EFE6).withAlpha(90)),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (widget.busy)
                      SizedBox(
                        width: s * 0.22,
                        height: s * 0.22,
                        child: const CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFF4EFE6)),
                      )
                    else
                      Text(
                        widget.initial,
                        style: TextStyle(
                          fontFamily: AppFonts.serif,
                          fontStyle: FontStyle.italic,
                          fontSize: s * 0.31,
                          height: 1,
                          color: const Color(0xFFF4EFE6),
                        ),
                      ),
                    SizedBox(height: s * 0.04),
                    Text(
                      widget.label,
                      style: TextStyle(
                        fontSize: s * 0.075,
                        letterSpacing: 1.2,
                        color: const Color(0xFFF4EFE6),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A handwritten name and date with an underline that draws itself, like a
/// signature. Re-draws whenever [text] changes (e.g. after a check-in).
class SignatureLine extends StatelessWidget {
  final String text;
  final double width;

  const SignatureLine(this.text, {super.key, this.width = 170});

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    return TweenAnimationBuilder<double>(
      key: ValueKey(text),
      tween: Tween(begin: 0, end: 1),
      duration: AppMotion.of(context, const Duration(milliseconds: 900)),
      curve: Curves.easeInOutCubic,
      builder: (_, t, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRect(
            child: Align(
              alignment: Alignment.centerLeft,
              widthFactor: t,
              child: Text(
                text,
                style: TextStyle(fontFamily: AppFonts.hand, fontSize: 26, color: l.ink, height: 1.1),
              ),
            ),
          ),
          CustomPaint(size: Size(width, 8), painter: _StrokePainter(t, l.ink)),
        ],
      ),
    );
  }
}

class _StrokePainter extends CustomPainter {
  final double t;
  final Color color;
  _StrokePainter(this.t, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(2, size.height * 0.65)
      ..cubicTo(size.width * 0.27, size.height * 0.1, size.width * 0.6, size.height, size.width - 2, size.height * 0.35);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * t),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_StrokePainter o) => o.t != t || o.color != color;
}

/// The header every page shares: a back arrow when the page was pushed, an
/// optional mono kicker, the serif title and any actions on the right.
class PageTitle extends StatelessWidget {
  final String title;
  final String? kicker;
  final List<Widget> actions;

  const PageTitle(this.title, {super.key, this.kicker, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    final canPop = ModalRoute.of(context)?.canPop ?? false;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (canPop)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back),
                style: IconButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(36, 36)),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (kicker != null) ...[MonoLabel(kicker!), const SizedBox(height: 4)],
                Text(title, style: Theme.of(context).textTheme.displaySmall),
              ],
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

/// A whole page in the ledger look: paper, a [PageTitle], then [children]
/// in one centred column.
class LedgerPage extends StatelessWidget {
  final String title;
  final String? kicker;
  final List<Widget> actions;
  final List<Widget> children;
  final double maxWidth;
  final Widget? floatingActionButton;

  const LedgerPage({
    super.key,
    required this.title,
    this.kicker,
    this.actions = const [],
    required this.children,
    this.maxWidth = 760,
    this.floatingActionButton,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: floatingActionButton,
      body: SafeArea(
        child: ResponsiveContent(
          maxWidth: maxWidth,
          child: ListView(
            padding: EdgeInsets.fromLTRB(24, 20, 24, floatingActionButton == null ? 40 : 96),
            children: [PageTitle(title, kicker: kicker, actions: actions), ...children],
          ),
        ),
      ),
    );
  }
}

/// Totals across the top of a page: mono labels over serif figures,
/// separated by hairlines, ruled above and below. No box.
class FigureStrip extends StatelessWidget {
  final List<(String label, String value, Color? color)> items;

  const FigureStrip(this.items, {super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: l.rule), bottom: BorderSide(color: l.rule))),
      child: IntrinsicHeight(
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) VerticalDivider(width: 32, color: l.rule),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MonoLabel(items[i].$1.toUpperCase(), size: 11),
                    const SizedBox(height: 6),
                    Figure(items[i].$2, size: 26, color: items[i].$3),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// What an empty list says: one quiet serif line and, optionally, a link
/// to add the first entry.
class EmptyNote extends StatelessWidget {
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  const EmptyNote(this.text, {super.key, this.actionLabel, this.onAction});

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 20),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: l.rule))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text, style: TextStyle(fontFamily: AppFonts.serif, fontStyle: FontStyle.italic, fontSize: 18, color: l.muted)),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 6),
            TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 36), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
              onPressed: onAction,
              child: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
  }
}

/// Title row for a bottom sheet. The sheet theme already draws the grab
/// handle, so sheets must not draw their own.
class SheetTitle extends StatelessWidget {
  final String text;
  final VoidCallback? onClose;

  const SheetTitle(this.text, {super.key, this.onClose});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(child: Text(text, style: Theme.of(context).textTheme.headlineSmall)),
          if (onClose != null) IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: onClose),
        ],
      ),
    );
  }
}

/// Small text label above a group of fields in a form.
class FieldLabel extends StatelessWidget {
  final String text;
  const FieldLabel(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: context.ledger.muted)),
      );
}

/// Edit / delete menu for an entry.
class EntryMenu extends StatelessWidget {
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const EntryMenu({super.key, required this.onEdit, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'More',
      icon: Icon(Icons.more_horiz, color: context.ledger.muted),
      onSelected: (a) => a == 'edit' ? onEdit() : onDelete(),
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'edit', child: Text('Edit')),
        PopupMenuItem(value: 'delete', child: Text('Delete', style: TextStyle(color: context.ledger.wax))),
      ],
    );
  }
}

/// A plain status word in a colour, e.g. "Active" in moss, "Claim filed" in
/// ochre. No pill.
class StatusWord extends StatelessWidget {
  final String text;
  final Color color;
  const StatusWord(this.text, this.color, {super.key});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(text, style: TextStyle(fontSize: 12.5, color: color, fontWeight: FontWeight.w500)),
        ],
      );
}

/// One record in a list: serif title, a muted line under it, a figure on
/// the right, an edit menu, then any detail lines. Ruled, never boxed.
class Entry extends StatelessWidget {
  final String title;
  final String? meta;
  final String? figure;
  final Color? figureColor;
  final Widget? menu;
  final List<Widget> children;
  final bool topRule;
  final VoidCallback? onTap;

  const Entry({
    super.key,
    required this.title,
    this.meta,
    this.figure,
    this.figureColor,
    this.menu,
    this.children = const [],
    this.topRule = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final side = BorderSide(color: l.rule);
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(0, 16, 0, 16),
        decoration: BoxDecoration(border: Border(bottom: side, top: topRule ? side : BorderSide.none)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: TextStyle(fontFamily: AppFonts.serif, fontSize: 20, height: 1.2, color: l.ink)),
                      if (meta != null && meta!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(meta!, style: TextStyle(fontSize: 13, color: l.muted)),
                      ],
                    ],
                  ),
                ),
                if (figure != null) ...[
                  const SizedBox(width: 12),
                  Padding(padding: const EdgeInsets.only(top: 2), child: Figure(figure!, size: 20, color: figureColor)),
                ],
                ?menu,
              ],
            ),
            if (children.isNotEmpty) ...[const SizedBox(height: 12), ...children],
          ],
        ),
      ),
    );
  }
}

/// Small labelled facts laid out in a wrap: PLATE / ABC123, VIN / ...
/// A fact with [copy] set is copied when tapped.
class Facts extends StatelessWidget {
  final List<(String label, String value)> items;
  final void Function(String label, String value)? onCopy;
  final Set<String> copyable;

  const Facts(this.items, {super.key, this.onCopy, this.copyable = const {}});

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    return Wrap(
      spacing: 28,
      runSpacing: 10,
      children: [
        for (final (label, value) in items.where((e) => e.$2.trim().isNotEmpty))
          InkWell(
            onTap: copyable.contains(label) && onCopy != null ? () => onCopy!(label, value) : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                MonoLabel(label.toUpperCase(), size: 10.5),
                const SizedBox(height: 2),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(value, style: TextStyle(fontSize: 14, color: l.ink, fontFeatures: AppFonts.tabular)),
                  if (copyable.contains(label) && onCopy != null) ...[
                    const SizedBox(width: 4),
                    Icon(Icons.copy_rounded, size: 12, color: l.muted),
                  ],
                ]),
              ],
            ),
          ),
      ],
    );
  }
}

/// Tabular serif figure for money.
class Figure extends StatelessWidget {
  final String text;
  final double size;
  final Color? color;

  const Figure(this.text, {super.key, this.size = 48, this.color});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontFamily: AppFonts.serif,
        fontSize: size,
        height: 1.05,
        letterSpacing: -0.02 * size,
        color: color ?? context.ledger.ink,
        fontFeatures: AppFonts.tabular,
      ),
    );
  }
}
