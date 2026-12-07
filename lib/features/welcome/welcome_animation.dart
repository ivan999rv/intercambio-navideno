import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/app_config.dart';
import '../../app/theme/toco_theme.dart';
import '../../shared/widgets/centered_content.dart';

class WelcomeAnimation extends StatefulWidget {
  const WelcomeAnimation({required this.onComplete, super.key});

  static const duration = Duration(milliseconds: 2950);
  static const transitionDuration = Duration(milliseconds: 250);

  final VoidCallback onComplete;

  @override
  State<WelcomeAnimation> createState() => _WelcomeAnimationState();
}

class _WelcomeAnimationState extends State<WelcomeAnimation>
    with SingleTickerProviderStateMixin {
  static const _prompt = '¿Quién te';
  // Visible edges of the official artwork within its 2172 × 724 canvas.
  static const _logoLeftInset = 296 / 2172;
  static const _logoRightInset = 306 / 2172;
  static const _logoBottomInset = 69 / 724;
  static const _artworkWidth = 1 - _logoLeftInset - _logoRightInset;
  static const _artworkAlignment = Alignment(
    (_logoLeftInset - _logoRightInset) / (_logoLeftInset + _logoRightInset),
    0,
  );

  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: WelcomeAnimation.duration,
    )..addStatusListener(_handleStatus);
    _controller.forward();
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      widget.onComplete();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _progress(int start, int end) {
    final duration = WelcomeAnimation.duration.inMilliseconds;
    return Interval(
      start / duration,
      end / duration,
      curve: Curves.easeInOutCubic,
    ).transform(_controller.value);
  }

  TextPainter _layoutText(String text, TextStyle style, double width) =>
      TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.localeOf(context),
      )..layout(maxWidth: width);

  double _textHeight(String text, TextStyle style, double width) {
    final painter = _layoutText(text, style, width);
    final height = painter.height;
    painter.dispose();
    return height;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final promptStyle = theme.textTheme.headlineMedium!.copyWith(
      color: TocoPalette.cherryDeep,
    );
    final taglineStyle = theme.textTheme.bodyLarge!.copyWith(
      color: TocoPalette.goldInk,
      fontWeight: FontWeight.w500,
    );
    final logo = Image.asset(AppConfig.logo, fit: BoxFit.contain);

    return Semantics(
      container: true,
      liveRegion: true,
      label: 'Iniciando Tocó',
      child: ExcludeSemantics(
        child: CenteredContent(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              const questionGap = TocoSpace.xs;
              final question = _layoutText('?', promptStyle, width);
              final questionWidth = question.width;
              final questionDescent =
                  question.height -
                  question.computeDistanceToActualBaseline(
                    TextBaseline.alphabetic,
                  );
              question.dispose();
              final logoWidth = math.min(
                math.min(
                  width,
                  math.max(0, width - questionGap - questionWidth) /
                      _artworkWidth,
                ),
                math.min(320.0, MediaQuery.sizeOf(context).height * .9),
              );
              final logoHeight = logoWidth / 3;
              const taglineGap = TocoSpace.lg;
              const ruleHeight = 2.0;
              final textSpace = math.max(
                _textHeight(_prompt, promptStyle, width),
                _textHeight(AppConfig.tagline, taglineStyle, width) +
                    taglineGap +
                    TocoSpace.sm +
                    ruleHeight,
              );

              return AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  final promptIn = _progress(0, 600);
                  final logoIn = _progress(600, 1400);
                  final recenter = _progress(1400, 2200);
                  final questionOpacity = 1 - recenter;
                  final taglineIn = _progress(2200, 2800);

                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: textSpace,
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Opacity(
                            opacity: promptIn * (1 - recenter),
                            child: Transform.translate(
                              offset: Offset(0, 8 * (1 - promptIn)),
                              child: Text(
                                _prompt,
                                style: promptStyle,
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Transform.translate(
                        offset: Offset(0, 12 * (1 - recenter)),
                        child: Opacity(
                          opacity: logoIn,
                          child: Transform.scale(
                            scale: .95 + .05 * logoIn,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Align(
                                  widthFactor: _artworkWidth,
                                  alignment: _artworkAlignment,
                                  child: SizedBox(
                                    width: logoWidth,
                                    height: logoHeight,
                                    child: logo,
                                  ),
                                ),
                                SizedBox(width: questionGap * questionOpacity),
                                Padding(
                                  padding: EdgeInsets.only(
                                    bottom: math.max(
                                      0,
                                      logoHeight * _logoBottomInset -
                                          questionDescent,
                                    ),
                                  ),
                                  child: Align(
                                    widthFactor: questionOpacity,
                                    alignment: AlignmentDirectional.centerStart,
                                    child: Opacity(
                                      opacity: questionOpacity,
                                      child: Text(
                                        '?',
                                        style: promptStyle,
                                        softWrap: false,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        height: textSpace,
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: Padding(
                            padding: const EdgeInsets.only(top: taglineGap),
                            child: Opacity(
                              opacity: taglineIn,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: TocoSpace.xl,
                                    height: ruleHeight,
                                    decoration: const ShapeDecoration(
                                      color: TocoPalette.gold,
                                      shape: StadiumBorder(),
                                    ),
                                  ),
                                  const SizedBox(height: TocoSpace.sm),
                                  Text(
                                    AppConfig.tagline,
                                    style: taglineStyle,
                                    textAlign: TextAlign.center,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
