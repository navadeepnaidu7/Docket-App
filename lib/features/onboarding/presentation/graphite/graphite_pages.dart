/// Which illustration a page plays.
enum GraphiteScene { welcome, onDevice, autoAdd, live, order, ready }

/// A run of body copy. Runs with a [cue] turn from grey to white at that
/// second of the illustration, so the words arrive with the thing they name.
class GraphiteRun {
  const GraphiteRun(this.text, [this.cue]);

  final String text;
  final double? cue;
}

class GraphitePage {
  const GraphitePage({
    required this.scene,
    required this.title,
    required this.body,
    this.loop,
    required this.rest,
  });

  final GraphiteScene scene;
  final String title;
  final List<GraphiteRun> body;

  /// Seconds before the illustration replays. Null plays it once.
  final double? loop;

  /// The second whose frame stands in for the animation under reduced motion.
  final double rest;
}

/// Copy describes the whole wallet, by owner decision, so two lines run ahead
/// of the build: flights arriving on their own, and the next trip sorting to
/// the top (docs/features/visual-refresh.md tracks them). Cue times are tuned
/// against graphite_scenes.dart.
const List<GraphitePage> graphitePages = <GraphitePage>[
  GraphitePage(
    scene: GraphiteScene.welcome,
    title: 'Welcome to Docket',
    body: <GraphiteRun>[
      GraphiteRun('Your '),
      GraphiteRun('passports', 0.35),
      GraphiteRun(', '),
      GraphiteRun('IDs', 1.45),
      GraphiteRun(', '),
      GraphiteRun('cards', 2.45),
      GraphiteRun(' and '),
      GraphiteRun('tickets', 3.45),
      GraphiteRun(', together in one place on your phone.'),
    ],
    loop: 8.8,
    rest: 6,
  ),
  GraphitePage(
    scene: GraphiteScene.onDevice,
    title: 'Only on This Phone',
    body: <GraphiteRun>[
      GraphiteRun('Passports, government IDs and payment cards are '),
      GraphiteRun('encrypted', 2.85),
      GraphiteRun(' and stored on your device. '),
      GraphiteRun('They never leave it.', 3.6),
    ],
    loop: 8,
    rest: 5,
  ),
  GraphitePage(
    scene: GraphiteScene.autoAdd,
    title: 'Passes Add Themselves',
    body: <GraphiteRun>[
      GraphiteRun('Connect your accounts once. '),
      GraphiteRun('Flights, trains, buses and films', 1.6),
      GraphiteRun(' arrive on their own, or '),
      GraphiteRun('add any pass', 4.9),
      GraphiteRun(' from a photo or PDF.'),
    ],
    loop: 9.2,
    rest: 6.4,
  ),
  GraphitePage(
    scene: GraphiteScene.live,
    title: 'Live Updates',
    body: <GraphiteRun>[
      GraphiteRun('When a '),
      GraphiteRun('gate changes', 1.75),
      GraphiteRun(' or a train runs late, the pass updates itself and '),
      GraphiteRun('Docket lets you know.', 2.8),
    ],
    loop: 8,
    rest: 4.6,
  ),
  GraphitePage(
    scene: GraphiteScene.order,
    title: 'Beautifully in Order',
    body: <GraphiteRun>[
      GraphiteRun('Every pass gets '),
      GraphiteRun('its own design', 1.7),
      GraphiteRun('. Your '),
      GraphiteRun('next trip stays on top', 2.5),
      GraphiteRun(', and past ones '),
      GraphiteRun('move to the archive', 3.4),
      GraphiteRun('.'),
    ],
    loop: 8.6,
    rest: 2.9,
  ),
  GraphitePage(
    scene: GraphiteScene.ready,
    title: 'You’re All Set',
    body: <GraphiteRun>[
      GraphiteRun('Sign in', 2.9),
      GraphiteRun(' to add and sync your passes. Passports, IDs and cards '),
      GraphiteRun('work without an account.', 3.5),
    ],
    rest: 6,
  ),
];
