import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../meta/companions.dart';
import 'app_state.dart';

const _art = [
  [
    '...1....1.',
    '...12..21.',
    '...222222.',
    '...232232.',
    '...211114.',
    '.2222111..',
    '2222222...',
    '..1..1....',
  ],
  [
    '....33.33.',
    '...33333..',
    '...3.33...',
    '..2121222.',
    '.12121232.',
    '..2121211.',
    '...22222..',
    '....4.4...',
  ],
  [
    '..2....2..',
    '..222222..',
    '.2112112..',
    '.2132132..',
    '.2221222..',
    '..21112...',
    '..22122...',
    '...4.4....',
  ],
  [
    '...2......',
    '...22.....',
    '..222211..',
    '.22122222.',
    '2211222322',
    '.2211111..',
    '..2222....',
    '...22.....',
  ],
  [
    '.....1.1..',
    '..1.2222..',
    '.21.22322.',
    '.22222111.',
    '..2222....',
    '.122211...',
    '2222211...',
    '..4..4....',
  ],
];
const _colors = [0xffff8749, 0xffffc531, 0xffa789ff, 0xff4bdbea, 0xffef516a];
void drawPet(Canvas c, Familiar pet, double t) {
  final p = Paint()..isAntiAlias = false;
  final pulse = math.sin(t * 6);
  final art = _art[pet.index];
  final color = Color(_colors[pet.index]);
  c.save();
  c.translate(-5, -4 + (pulse * 1.5).roundToDouble());
  p.color = color.withAlpha(34);
  c.drawCircle(const Offset(5, 4), 7, p);
  p.color = pet == Familiar.pip ? color : const Color(0xffd9ffff);
  final lift = (math.sin(t * 12) * 2).roundToDouble();
  c.drawRect(Rect.fromLTWH(-2, 4 + lift, 3, 2), p);
  c.drawRect(
    Rect.fromLTWH(-3, 3 + lift, 2, 2),
    p..color = const Color(0xfffff4ce),
  );
  for (int y = 0; y < art.length; y++) {
    for (int x = 0; x < art[y].length; x++) {
      final cell = art[y][x];
      if (cell == '.') continue;
      p.color = switch (cell) {
        '1' => const Color(0xffffedc6),
        '2' => color,
        '3' =>
          pet == Familiar.buzz && y < 3
              ? const Color(0xffbcf5ff)
              : t % 3.4 < 0.14
              ? color
              : const Color(0xff23142d),
        _ => const Color(0xff743147),
      };
      c.drawRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1), p);
    }
  }
  c.restore();
}

class _Portrait extends CustomPainter {
  final Familiar pet;
  final Animation<double> clock;
  _Portrait(this.pet, this.clock) : super(repaint: clock);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(4);
    drawPet(canvas, pet, clock.value * math.pi * 2);
  }

  @override
  bool shouldRepaint(_Portrait old) => pet != old.pet;
}

class FamiliarButton extends StatelessWidget {
  const FamiliarButton({super.key});
  @override
  Widget build(BuildContext context) => TextButton.icon(
    icon: const Icon(Icons.pets),
    label: const Text('Companions'),
    onPressed: () => Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const FamiliarScreen()),
    ),
  );
}

class FamiliarScreen extends StatefulWidget {
  const FamiliarScreen({super.key});
  @override
  State<FamiliarScreen> createState() => _FamiliarScreenState();
}

class _FamiliarScreenState extends State<FamiliarScreen>
    with SingleTickerProviderStateMixin {
  late final clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 6283),
  )..repeat();
  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xff151423),
    appBar: AppBar(
      title: const Text('Companions'),
      actions: [
        TextButton(onPressed: companions.refresh, child: const Text('Restore')),
      ],
    ),
    body: ListenableBuilder(
      listenable: companions,
      builder: (context, _) {
        final save = AppState.save;
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            const Text(
              'Cosmetic only   /   One-time purchases',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70),
            ),
            if (companions.message.isNotEmpty)
              Text(
                companions.message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.amber),
              ),
            for (final pet in Familiar.values)
              Builder(
                builder: (_) {
                  final owned = companions.unlocked(pet, save);
                  final active = companions.selected == pet;
                  final price = companions.products[pet.product]?.price;
                  final accent = Color(_colors[pet.index]);
                  return Card(
                    color: Color.lerp(
                      const Color(0xff212139),
                      accent,
                      active ? 0.18 : 0.04,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: accent.withAlpha(active ? 200 : 52),
                      ),
                    ),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      leading: CustomPaint(
                        size: const Size(58, 54),
                        painter: _Portrait(pet, clock),
                      ),
                      title: Text(
                        pet.title,
                        style: TextStyle(
                          color: accent,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      subtitle: Text(
                        pet.species,
                        style: const TextStyle(color: Colors.white70),
                      ),
                      trailing: owned
                          ? OutlinedButton(
                              onPressed: () =>
                                  companions.equip(active ? null : pet, save),
                              child: Text(active ? 'Unequip' : 'Equip'),
                            )
                          : pet.gate != null
                          ? Text(
                              pet == Familiar.buzz
                                  ? 'Clear Honeyrise'
                                  : 'Clear Moonfen',
                              style: const TextStyle(color: Colors.white70),
                            )
                          : price == null
                          ? const Text(
                              'Unavailable',
                              style: TextStyle(color: Colors.white54),
                            )
                          : FilledButton(
                              onPressed: companions.busy
                                  ? null
                                  : () => companions.buy(pet),
                              child: Text(price),
                            ),
                    ),
                  );
                },
              ),
          ],
        );
      },
    ),
  );
}
