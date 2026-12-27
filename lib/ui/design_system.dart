/// Mm Cut design system (v0.8.0 responsive refresh).
///
/// One source for spacing, radius, touch targets and the shared
/// building blocks every screen uses (section header, tool button,
/// empty state, status banner, progress row). Screens compose these
/// instead of inventing ad-hoc paddings/styles, so home, editor,
/// panels, diagnostics and help stay visually consistent in light
/// and dark. Burmese-first labels: Burmese where it helps a Myanmar
/// creator, short English beside it.
library;

import 'package:flutter/material.dart';

/// Spacing scale: 4 / 8 / 12 / 16 / 24 / 32.
abstract final class MmSpace {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;

  /// Minimum touch target (Material / WCAG): never below 48.
  static const touch = 48.0;

  /// Page gutter: 16 on phones, 24 on wider windows.
  static double gutter(double width) => width >= 760 ? xl : lg;
}

/// Responsive breakpoints (logical px). Phone portrait is the
/// CapCut layout (preview / timeline / bottom tool bar); at
/// [expanded] the editor switches to rail + side panel, and
/// landscape phones (wide, short) use that layout too.
abstract final class MmBreakpoints {
  static const compact = 360.0; // smallest phones (320-359)
  static const medium = 600.0; // large phone / small tablet
  static const expanded = 900.0; // tablet landscape / desktop
  static const large = 1200.0; // wide desktop
  static bool isCompact(double w) => w < compact;
  static bool isPhone(double w) => w < medium;
  static bool isExpanded(double w) => w >= expanded;

  /// Editor side-panel width: never starves the preview.
  static double panelWidth(double w) =>
      w < expanded ? 300 : (w < large ? 360 : 400);
}

/// Radius scale.
abstract final class MmRadius {
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const pill = 999.0;
  static BorderRadius get card => BorderRadius.circular(lg);
  static BorderRadius get control => BorderRadius.circular(md);
  static BorderRadius get sheet =>
      const BorderRadius.vertical(top: Radius.circular(xl));
}

/// Type scale (sizes; weights live in the theme textTheme).
abstract final class MmType {
  static const display = 24.0;
  static const title = 20.0;
  static const subtitle = 16.0;
  static const body = 14.0;
  static const caption = 12.5;
  static const label = 12.0;
}

/// Consistent section heading: icon + title + optional subtitle and
/// trailing action. Used on home, panels, diagnostics and help.
class MmSectionHeader extends StatelessWidget {
  const MmSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 20, color: scheme.primary),
          const SizedBox(width: MmSpace.sm),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.titleMedium,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (subtitle != null) ...[
                const SizedBox(height: MmSpace.xs),
                Text(
                  subtitle!,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

/// One grouped tool in the editor bottom bar / rail: icon + short
/// label, >=48px target, selected pill, full semantics label.
class MmToolButton extends StatelessWidget {
  const MmToolButton({
    super.key,
    required this.icon,
    required this.label,
    required this.semanticsLabel,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String semanticsLabel;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = selected ? scheme.primary : scheme.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: selected,
      label: semanticsLabel,
      child: Tooltip(
        message: semanticsLabel,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(MmRadius.md),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: MmSpace.touch,
              minHeight: 62,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 2,
                vertical: MmSpace.sm,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? scheme.primaryContainer
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(MmRadius.pill),
                    ),
                    child: Icon(icon, size: 22, color: fg),
                  ),
                  if (label.isNotEmpty) const SizedBox(height: 2),
                  if (label.isNotEmpty)
                    SizedBox(
                      width: double.infinity,
                      child: Text(
                        label,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: MmType.label,
                          height: 1.35,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: fg,
                          fontFamilyFallback: const ['Noto Sans Myanmar'],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Consistent empty state: icon, title, hint, optional action.
class MmEmptyState extends StatelessWidget {
  const MmEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.hint,
    this.action,
  });

  final IconData icon;
  final String title;
  final String hint;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(MmSpace.xl),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: MmRadius.card,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: scheme.primaryContainer,
            child: Icon(icon, size: 24, color: scheme.onPrimaryContainer),
          ),
          const SizedBox(height: MmSpace.md),
          Text(
            title,
            style: Theme.of(context).textTheme.titleSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: MmSpace.xs),
          Text(
            hint,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
          if (action != null) ...[const SizedBox(height: MmSpace.lg), action!],
        ],
      ),
    );
  }
}

enum MmStatusKind { info, success, error }

/// Consistent inline status banner (info / success / error).
class MmStatusBanner extends StatelessWidget {
  const MmStatusBanner({
    super.key,
    required this.message,
    this.kind = MmStatusKind.info,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final MmStatusKind kind;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (bg, fg, icon) = switch (kind) {
      MmStatusKind.info => (
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
        Icons.info_outline,
      ),
      MmStatusKind.success => (
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
        Icons.check_circle_outline,
      ),
      MmStatusKind.error => (
        scheme.errorContainer,
        scheme.onErrorContainer,
        Icons.error_outline,
      ),
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: MmSpace.md,
        vertical: MmSpace.sm,
      ),
      decoration: BoxDecoration(color: bg, borderRadius: MmRadius.control),
      child: Row(
        children: [
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: MmSpace.sm),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: fg),
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
        ],
      ),
    );
  }
}

/// Consistent progress row: label + bar + percent.
class MmProgressRow extends StatelessWidget {
  const MmProgressRow({super.key, required this.label, required this.fraction});

  final String label;

  /// 0..1, or null for indeterminate.
  final double? fraction;

  @override
  Widget build(BuildContext context) {
    final pct = fraction == null
        ? ''
        : ' · ${(fraction!.clamp(0, 1) * 100).round()}%';
    return Semantics(
      label: '$label$pct',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LinearProgressIndicator(
            value: fraction?.clamp(0, 1),
            minHeight: 6,
            borderRadius: BorderRadius.circular(MmRadius.pill),
          ),
          const SizedBox(height: 6),
          Text(
            '$label$pct',
            style: Theme.of(context).textTheme.bodySmall,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

/// Highlight card for the one thing that matters on a panel
/// (export summary, AI model status): icon + title + body +
/// optional full-width action. Keeps panels scannable instead
/// of a wall of equal-weight text.
class MmSummaryCard extends StatelessWidget {
  const MmSummaryCard({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });
  final IconData icon;
  final String title;
  final String body;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(MmSpace.lg),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.55),
        borderRadius: MmRadius.card,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, color: scheme.primary, size: 22),
              const SizedBox(width: MmSpace.sm),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: MmSpace.sm),
          Text(
            body,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          if (action != null) ...[const SizedBox(height: MmSpace.md), action!],
        ],
      ),
    );
  }
}

/// Bottom-sheet drag handle (phone tool panel / help).
class MmDragHandle extends StatelessWidget {
  const MmDragHandle({super.key});
  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 44,
      height: 5,
      margin: const EdgeInsets.only(top: MmSpace.sm, bottom: MmSpace.xs),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.outline,
        borderRadius: BorderRadius.circular(MmRadius.pill),
      ),
    ),
  );
}

/// Shared snackbar: floating, inset, close icon, max 4 lines.
/// Error snackbars stay longer. Theme supplies shape/colors.
void showMmSnack(BuildContext context, String message, {bool error = false}) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(message, maxLines: 4, overflow: TextOverflow.ellipsis),
      duration: Duration(seconds: error ? 8 : 4),
      showCloseIcon: true,
    ),
  );
}
