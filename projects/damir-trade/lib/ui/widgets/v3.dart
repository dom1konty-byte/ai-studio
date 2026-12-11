import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'common.dart';

/// Длительность анимации; при «уменьшить движение» — ноль.
Duration motion(BuildContext context, [int ms = 250]) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: ms);

const _grey = Color(0xFF8D8D92);

/// Белый блок/строка: радиус 22, рамка `#ECECEA`.
class WhiteBlock extends StatelessWidget {
  const WhiteBlock({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
    this.margin = const EdgeInsets.only(bottom: 10),
    this.borderColor,
  });
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final EdgeInsets margin;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(DisciploColors.radius);
    return Padding(
      padding: margin,
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: r,
          side: BorderSide(color: borderColor ?? context.dc.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: onTap == null
            ? Padding(padding: padding, child: child)
            : InkWell(
                onTap: onTap,
                child: Padding(padding: padding, child: child),
              ),
      ),
    );
  }
}

/// Светлая «таблетка» в шапке: чёрный текст на `#F2F2F0`.
class PillButton extends StatelessWidget {
  const PillButton({super.key, required this.label, this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: Opacity(
        opacity: onTap == null ? 0.4 : 1,
        child: Material(
          color: context.dc.segment,
          borderRadius: BorderRadius.circular(30),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
              child: Text(
                label,
                maxLines: 1,
                style: GoogleFonts.inter(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: DisciploColors.text,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Маленькая «таблетка»-фильтр на светлой подложке.
class FilterPill extends StatelessWidget {
  const FilterPill({
    super.key,
    required this.label,
    required this.on,
    required this.onTap,
  });
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? DisciploColors.text : Colors.white,
        shape: StadiumBorder(
          side: BorderSide(color: on ? DisciploColors.text : context.dc.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: on ? Colors.white : DisciploColors.text,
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

/// Круглая кнопка в шапке (шестерёнка, назад, закрыть).
class RoundHeaderButton extends StatelessWidget {
  const RoundHeaderButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: const Color(0xFF1A1A1C),
        shape: const CircleBorder(side: BorderSide(color: Color(0xFF2A2A2C))),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: 46,
            height: 46,
            child: Icon(icon, color: const Color(0xFFDDDDDD), size: 22),
          ),
        ),
      ),
    );
  }
}

enum Metal { silver, gold }

/// Металлическая карточка с тенью и одноразовым бликом при показе.
class MetalCard extends StatefulWidget {
  const MetalCard({
    super.key,
    required this.metal,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(22, 18, 22, 18),
    this.margin = EdgeInsets.zero,
  });
  final Metal metal;
  final Widget child;
  final EdgeInsets padding;
  final EdgeInsets margin;

  @override
  State<MetalCard> createState() => _MetalCardState();
}

class _MetalCardState extends State<MetalCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(24);
    return Padding(
      padding: widget.margin,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: widget.metal == Metal.gold
              ? DisciploColors.goldGradient
              : DisciploColors.silverGradient,
          borderRadius: r,
          boxShadow: const [
            BoxShadow(
              color: Color(0x47000000),
              blurRadius: 30,
              offset: Offset(0, 16),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: r,
          child: Stack(
            children: [
              Padding(
                padding: widget.padding,
                child: DefaultTextStyle.merge(
                  style: const TextStyle(color: DisciploColors.metalText),
                  child: widget.child,
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _c,
                    builder: (context, _) {
                      if (_c.isCompleted || _c.value == 0) {
                        return const SizedBox.shrink();
                      }
                      return DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: const Alignment(-1, -0.5),
                            end: const Alignment(-0.2, 0.5),
                            colors: const [
                              Color(0x00FFFFFF),
                              Color(0x66FFFFFF),
                              Color(0x00FFFFFF),
                            ],
                            transform: _Slide(
                              -0.5 + 1.7 * Curves.easeInOut.transform(_c.value),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Slide extends GradientTransform {
  const _Slide(this.p);
  final double p;

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) =>
      Matrix4.translationValues(bounds.width * p, 0, 0);
}

/// Подпись на металле: ЗАГЛАВНЫЕ, разрядка 3, 11.5sp w600.
class MetalLabel extends StatelessWidget {
  const MetalLabel(this.text, {super.key, this.children = const []});
  final String text;
  final List<InlineSpan> children;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      text: text.toUpperCase(),
      children: children,
      style: const TextStyle(
        fontSize: 11.5,
        letterSpacing: 3,
        fontWeight: FontWeight.w600,
        color: DisciploColors.metalText,
      ),
    ),
  );
}

/// Полоса прогресса 5dp с плавной анимацией.
class AnimBar extends StatelessWidget {
  const AnimBar({super.key, required this.value, this.height = 5});
  final double value;
  final double height;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: value.clamp(0, 1)),
      duration: motion(context, 500),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => ClipRRect(
        borderRadius: BorderRadius.circular(height),
        child: LinearProgressIndicator(
          value: v,
          minHeight: height,
          backgroundColor: const Color(0x26000000),
          color: DisciploColors.metalText,
        ),
      ),
    );
  }
}

/// Число, которое плавно «докручивается» при изменении.
class AnimatedNumber extends StatelessWidget {
  const AnimatedNumber({
    super.key,
    required this.value,
    required this.format,
    required this.style,
    this.suffix,
    this.suffixStyle,
    this.textKey,
  });
  final Key? textKey;
  final double value;
  final String Function(double) format;
  final TextStyle style;
  final String? suffix;
  final TextStyle? suffixStyle;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: value),
      duration: motion(context, 450),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => suffix == null
          ? Text(format(v), key: textKey, style: style, maxLines: 1)
          : Text.rich(
              TextSpan(
                text: format(v),
                style: style,
                children: [TextSpan(text: suffix, style: suffixStyle)],
              ),
              key: textKey,
              maxLines: 1,
            ),
    );
  }
}

/// Стиль большого числа шапки: 56sp w600.
TextStyle bigStyle([Color color = Colors.white]) => GoogleFonts.inter(
  fontSize: 56,
  height: 1.1,
  fontWeight: FontWeight.w600,
  letterSpacing: -1.5,
  color: color,
  fontFeatures: const [FontFeature.tabularFigures()],
);

/// Маленькая серая единица рядом с большим числом.
TextStyle bigUnitStyle() =>
    GoogleFonts.inter(fontSize: 24, fontWeight: FontWeight.w500, color: _grey);

/// Список-сливер из обычных виджетов.
Widget sheetList(List<Widget> children) => SliverPadding(
  padding: const EdgeInsets.symmetric(horizontal: 18),
  sliver: SliverList(delegate: SliverChildListDelegate(children)),
);

/// Каркас экрана вкладки: чёрная шапка (заголовок, подзаголовок, большое
/// число + «таблетка», карточка) и светлая подложка со скруглением 34.
/// Шестерёнку рисует оболочка приложения поверх правого верхнего угла.
class V3Screen extends StatelessWidget {
  const V3Screen({
    super.key,
    required this.title,
    this.subtitle,
    this.big,
    this.pill,
    this.card,
    this.headerExtra,
    required this.slivers,
  });
  final String title;
  final String? subtitle;
  final Widget? big;
  final Widget? pill;
  final Widget? card;
  final Widget? headerExtra;
  final List<Widget> slivers;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final top = (mq.padding.top < 12 ? 12.0 : mq.padding.top) + 18;
    final bottomInset = mq.padding.bottom;
    final header = MediaQuery(
      data: mq.copyWith(textScaler: mq.textScaler.clamp(maxScaleFactor: 1.25)),
      child: Padding(
        padding: EdgeInsets.only(top: top),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22),
              child: SizedBox(
                height: 46,
                child: Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            title,
                            style: GoogleFonts.inter(
                              fontSize: 34,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.5,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 56),
                  ],
                ),
              ),
            ),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 14, 22, 0),
                child: Text(
                  subtitle!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(fontSize: 16, color: _grey),
                ),
              ),
            if (big != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 2, 22, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FittedBox(fit: BoxFit.scaleDown, child: big),
                      ),
                    ),
                    if (pill != null) ...[const SizedBox(width: 12), pill!],
                  ],
                ),
              ),
            if (headerExtra != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 4, 22, 0),
                child: headerExtra,
              ),
            if (card != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 0),
                child: card,
              ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Narrow(
        child: ColoredBox(
          color: DisciploColors.header,
          child: Column(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: mq.size.height * 0.62),
                child: SingleChildScrollView(child: header),
              ),
              Expanded(
                child: Material(
                  color: DisciploColors.background,
                  clipBehavior: Clip.antiAlias,
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(34),
                    ),
                  ),
                  child: CustomScrollView(
                    slivers: [
                      const SliverToBoxAdapter(child: SizedBox(height: 20)),
                      ...slivers,
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: DisciploColors.navClearance + bottomInset,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Каркас вторичного экрана (настройки, форма сделки): чёрная шапка с кнопкой
/// слева и заголовком, светлая подложка с белыми строками.
class V3Page extends StatelessWidget {
  const V3Page({
    super.key,
    required this.title,
    required this.leading,
    this.trailing,
    required this.body,
  });
  final String title;
  final Widget leading;
  final Widget? trailing;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final top = (mq.padding.top < 12 ? 12.0 : mq.padding.top) + 12;
    return Scaffold(
      backgroundColor: DisciploColors.header,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Narrow(
          child: Column(
            children: [
              MediaQuery(
                data: mq.copyWith(
                  textScaler: mq.textScaler.clamp(maxScaleFactor: 1.25),
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(18, top, 18, 18),
                  child: Row(
                    children: [
                      leading,
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 28,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.4,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      if (trailing != null) ...[
                        const SizedBox(width: 8),
                        trailing!,
                      ],
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Material(
                  color: DisciploColors.background,
                  clipBehavior: Clip.antiAlias,
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(34),
                    ),
                  ),
                  child: body,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Группа в белом блоке с заголовком КАПСОМ и счётчиком.
class SheetGroup extends StatelessWidget {
  const SheetGroup({
    super.key,
    required this.title,
    this.trailing,
    required this.children,
  });
  final String title;
  final String? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return WhiteBlock(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title.toUpperCase(),
                    style: const TextStyle(
                      fontSize: 11,
                      letterSpacing: 2.5,
                      fontWeight: FontWeight.w600,
                      color: _grey,
                    ),
                  ),
                ),
                if (trailing != null)
                  Text(
                    trailing!,
                    style: DisciploText.number(
                      size: 11,
                      weight: FontWeight.w600,
                      color: _grey,
                      letterSpacing: 2,
                    ),
                  ),
              ],
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}
