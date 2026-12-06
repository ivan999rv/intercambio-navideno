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

  double _textHeight(String text, TextStyle style, double width) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.localeOf(context),
    )..layout(maxWidth: width);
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
              final logoWidth = math.min(
                width,
                math.min(320.0, MediaQuery.sizeOf(context).height * .9),
              );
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
                            child: SizedBox(
                              width: logoWidth,
                              child: AspectRatio(
                                aspectRatio: 3,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    logo,
                                    Positioned(
                                      left: logoWidth * .84,
                                      bottom: logoWidth * .08,
                                      child: Opacity(
                                        opacity: 1 - recenter,
                                        child: Text('?', style: promptStyle),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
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
