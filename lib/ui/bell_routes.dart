/// World coordinates are logical pixels. A perch is a one-way landing
/// surface. A signal is measured at the player's feet.
typedef Perch = (int, int, int);
typedef Signal = (int, int);

class BellRoute {
  final String name, opening, objective, closing, guardian;
  final int sky, accent;
  final List<Perch> perches;
  final List<Signal> hazards, signals;
  final List<int> enemies;
  const BellRoute(
    this.name,
    this.opening,
    this.objective,
    this.closing,
    this.guardian,
    this.sky,
    this.accent,
    this.perches,
    this.hazards,
    this.signals,
    this.enemies,
  );
}

const routes = [
  BellRoute(
    'I   /   The Stolen Voice',
    'Mara: Finn? Two rings means come home.',
    'Cut the cage or climb for the whistle.',
    '',
    'Hollow Toll',
    0xffe47754,
    0xffffc65b,
    [
      (226, 312, 136),
      (382, 466, 128),
      (505, 584, 97),
      (625, 760, 67),
      (828, 917, 134),
    ],
    [(316, 368), (769, 817), (937, 986)],
    [],
    [180, 441, 877],
  ),
  BellRoute(
    'II   /   Lantern Fen',
    'Nell: My little ones followed his song.',
    'Touch three lost moths. Follow their light.',
    'Nell: He was ringing the flood alarm.',
    '',
    0xff159c98,
    0xff97ffe3,
    [
      (125, 272, 128),
      (306, 412, 97),
      (462, 522, 126),
      (616, 770, 126),
      (810, 945, 87),
      (1005, 1102, 125),
      (1150, 1255, 99),
      (1290, 1400, 134),
    ],
    [(275, 342), (526, 590), (970, 1035), (1260, 1321)],
    [(203, 128), (706, 126), (1190, 99)],
    [367, 568, 894, 1140],
  ),
  BellRoute(
    'III   /   The Glassworks',
    'Mara: His handprints. Inside the glass.',
    'Cut both seals to wake the smith.',
    'The smith: I cast those bells to warn you.',
    'Kiln Widow',
    0xffb82c51,
    0xffff9054,
    [
      (185, 318, 124),
      (341, 467, 88),
      (545, 660, 135),
      (685, 812, 99),
      (851, 972, 131),
    ],
    [(85, 133), (470, 532), (613, 670), (825, 875), (982, 1031)],
    [(266, 124), (916, 131)],
    [165, 389, 585, 774, 1004],
  ),
  BellRoute(
    'IV   /   Run the Aqueduct',
    'Finn: The dam broke. Run, Mara!',
    'Outrun the tide. Leap over steam.',
    'Mara: You stayed to hold the sluice alone?',
    '',
    0xff526edd,
    0xff95dfff,
    [
      (136, 301, 128),
      (325, 405, 102),
      (483, 576, 139),
      (608, 774, 107),
      (821, 913, 125),
      (963, 1105, 91),
      (1140, 1254, 132),
    ],
    [
      (177, 242),
      (398, 473),
      (539, 596),
      (678, 751),
      (825, 887),
      (990, 1057),
      (1165, 1225),
      (1301, 1371),
    ],
    [],
    [308, 519, 745, 902, 1117, 1287],
  ),
  BellRoute(
    'V   /   The Last Signal',
    'Finn: Ring the roots. Let everyone hear.',
    'Wake the roots from left to right.',
    'Two notes. Two voices. Home.',
    'Root Choir',
    0xff804b9b,
    0xfff5dc85,
    [
      (91, 214, 133),
      (261, 374, 99),
      (420, 564, 65),
      (591, 698, 125),
      (743, 845, 88),
      (901, 1024, 132),
    ],
    [(218, 276), (373, 436), (571, 636), (702, 773), (885, 947)],
    [(151, 133), (485, 65), (950, 132)],
    [236, 458, 646, 806, 970],
  ),
];

/// Second halves use world coordinates so the camera never cuts between
/// the original puzzle and the crossing. Each crest is above a safe ledge.
class Crossing {
  final String name, line;
  final List<Perch> ledges;
  final List<Signal> vents, crests;
  final List<int> foes;
  final int sentry;
  const Crossing(
    this.name,
    this.line,
    this.ledges,
    this.vents,
    this.crests,
    this.foes,
    this.sentry,
  );
}

const crossings = [
  Crossing(
    'The Charcoal Road',
    'Pip’s tracks lead up. Three sparks mend one heart.',
    [
      (1140, 1258, 132),
      (1300, 1415, 101),
      (1470, 1555, 74),
      (1604, 1716, 113),
      (1812, 1920, 134),
      (1960, 2084, 95),
      (2132, 2250, 64),
      (2340, 2460, 137),
      (2510, 2615, 103),
      (2670, 2795, 132),
    ],
    [
      (1278, 1330),
      (1580, 1640),
      (1830, 1890),
      (2110, 2170),
      (2390, 2450),
      (2640, 2690),
    ],
    [(1370, 101), (2200, 64), (2575, 103)],
    [1202, 1512, 1772, 2050, 2322, 2730],
    1930,
  ),
  Crossing(
    'Glowcap Reach',
    'Nell: My lanterns rise when you jump on them.',
    [
      (1450, 1565, 128),
      (1620, 1765, 76),
      (1820, 1930, 113),
      (2020, 2140, 135),
      (2220, 2325, 75),
      (2360, 2472, 111),
      (2520, 2640, 136),
      (2715, 2860, 74),
      (2920, 3080, 111),
    ],
    [
      (1568, 1630),
      (1790, 1858),
      (1945, 2010),
      (2160, 2240),
      (2410, 2485),
      (2660, 2732),
      (2890, 2952),
      (3055, 3120),
    ],
    [(1705, 76), (2280, 75), (2800, 74)],
    [1540, 1850, 2270, 2450, 2770, 3100],
    2080,
  ),
  Crossing(
    'The Tempering Line',
    'Smith: Cut the incoming coal. Send it back!',
    [
      (1110, 1200, 128),
      (1290, 1410, 132),
      (1460, 1575, 94),
      (1620, 1740, 130),
      (1860, 1950, 123),
      (2000, 2120, 87),
      (2180, 2280, 133),
      (2320, 2460, 100),
      (2510, 2630, 67),
      (2680, 2795, 127),
    ],
    [
      (1210, 1270),
      (1400, 1475),
      (1650, 1720),
      (1870, 1935),
      (2100, 2170),
      (2270, 2335),
      (2480, 2545),
      (2690, 2765),
    ],
    [(1520, 94), (2050, 87), (2550, 67)],
    [1150, 1350, 1600, 1910, 2175, 2400, 2700],
    1780,
  ),
  Crossing(
    'The Spillway',
    'Finn: Ride the springs. Dash before the crest!',
    [
      (1450, 1552, 132),
      (1650, 1765, 84),
      (1830, 1940, 119),
      (2010, 2130, 132),
      (2200, 2310, 80),
      (2360, 2480, 117),
      (2530, 2660, 130),
      (2740, 2850, 84),
      (2925, 3070, 121),
    ],
    [
      (1520, 1600),
      (1690, 1760),
      (1870, 1930),
      (2140, 2220),
      (2340, 2410),
      (2580, 2650),
      (2810, 2870),
      (3020, 3090),
    ],
    [(1710, 84), (2260, 80), (2800, 84)],
    [1610, 1930, 2220, 2470, 2740, 3100],
    2370,
  ),
  Crossing(
    'The Choir Loft',
    'Finn: Cut their notes before they reach you.',
    [
      (1120, 1250, 132),
      (1295, 1395, 96),
      (1440, 1550, 64),
      (1620, 1760, 128),
      (1840, 1970, 133),
      (2020, 2145, 102),
      (2200, 2290, 68),
      (2330, 2440, 121),
      (2490, 2610, 87),
      (2670, 2770, 130),
    ],
    [
      (1160, 1220),
      (1370, 1430),
      (1590, 1650),
      (1790, 1850),
      (2020, 2090),
      (2230, 2305),
      (2450, 2525),
      (2650, 2720),
    ],
    [(1500, 64), (2250, 68), (2560, 87)],
    [1230, 1490, 1710, 2030, 2270, 2495, 2740],
    1930,
  ),
];

final expandedRoutes = List<BellRoute>.generate(routes.length, (i) {
  final a = routes[i], b = crossings[i];
  return BellRoute(
    a.name,
    a.opening,
    a.objective,
    a.closing,
    a.guardian,
    a.sky,
    a.accent,
    [...a.perches, ...b.ledges],
    [...a.hazards, ...b.vents],
    a.signals,
    [...a.enemies, ...b.foes],
  );
}, growable: false);
