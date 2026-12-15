// Calentamientos guiados: por zona del cuerpo (gimnasio) y por deporte
// (correr, nadar, bici). Catálogo local, sin servidor: funciona sin datos.
// El reproductor está en lib/screens/gym/warmup_player_screen.dart.
// Ver docs/GYM_MODULE.md (Calentamientos).

import 'package:flutter/material.dart';

/// Un movimiento del calentamiento: por tiempo ([seconds]) o por
/// repeticiones ([reps], opcionalmente [perSide]). Sin ninguno de los dos se
/// marca "Hecho" a mano y [detail] dice cuánto ("200 m suave").
class WarmupMove {
  final String name;

  /// Cómo hacerlo, en una o dos frases.
  final String cue;
  final int? seconds;
  final int? reps;
  final bool perSide;
  final String? detail;

  const WarmupMove(this.name, this.cue, {this.seconds, this.reps, this.perSide = false, this.detail});

  bool get timed => seconds != null;

  /// "30 s", "10 por lado", "12 repeticiones" o el detalle.
  String get amount {
    if (seconds != null) return seconds! >= 60 && seconds! % 60 == 0 ? '${seconds! ~/ 60} min' : '$seconds s';
    if (reps != null) return perSide ? '$reps por lado' : '$reps repeticiones';
    return detail ?? '';
  }

  /// Segundos aproximados (3 s por repetición; 60 s si es manual).
  int get approxSeconds => seconds ?? (reps != null ? reps! * 3 * (perSide ? 2 : 1) : 60);
}

class Warmup {
  final String id;
  final String title;
  final String subtitle;

  /// 'body' (zona del cuerpo) o 'sport'.
  final String group;
  final IconData icon;
  final List<WarmupMove> moves;

  const Warmup({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.group,
    required this.icon,
    required this.moves,
  });

  /// Minutos aproximados, redondeados hacia arriba.
  int get minutes => (moves.fold<int>(0, (s, m) => s + m.approxSeconds) / 60).ceil();
}

const warmups = <Warmup>[
  Warmup(
    id: 'upper',
    title: 'Brazos y hombros',
    subtitle: 'Para pecho, espalda, hombros y brazos',
    group: 'body',
    icon: Icons.fitness_center,
    moves: [
      WarmupMove('Círculos de brazos', 'Brazos extendidos a los lados. 15 s hacia adelante y 15 s hacia atrás, de pequeños a grandes.', seconds: 30),
      WarmupMove('Rotación de hombros', 'Sube los hombros a las orejas, llévalos atrás y bájalos. Lento y amplio.', seconds: 30),
      WarmupMove('Abrir y cerrar brazos', 'Abre los brazos atrás sacando pecho y crúzalos delante como un abrazo.', seconds: 30),
      WarmupMove('Retracción escapular', 'Brazos al frente. Junta los omóplatos sin doblar los codos y suelta.', reps: 12),
      WarmupMove('Y-T-W de pie', 'Inclínate un poco hacia adelante y dibuja una Y, una T y una W con los brazos. Eso es una repetición.', reps: 6),
      WarmupMove('Rotación torácica', 'En cuatro apoyos, mano en la nuca: lleva el codo al suelo y luego al techo siguiéndolo con la mirada.', reps: 8, perSide: true),
      WarmupMove('Flexiones en la pared', 'Manos en la pared a la altura del pecho, cuerpo recto. Baja controlado y empuja.', reps: 10),
      WarmupMove('Muñecas y codos', 'Gira las muñecas en ambos sentidos y flexiona y estira los codos.', seconds: 20),
    ],
  ),
  Warmup(
    id: 'lower',
    title: 'Piernas',
    subtitle: 'Para sentadilla, peso muerto, prensa y zancadas',
    group: 'body',
    icon: Icons.airline_seat_legroom_extra,
    moves: [
      WarmupMove('Marcha con rodillas arriba', 'Marcha en el sitio subiendo las rodillas a la cadera y moviendo los brazos.', seconds: 40),
      WarmupMove('Balanceo de pierna adelante-atrás', 'Apóyate en algo. Balancea la pierna estirada, cada vez un poco más alto.', reps: 10, perSide: true),
      WarmupMove('Balanceo lateral de pierna', 'De frente a la pared, balancea la pierna de lado a lado por delante del cuerpo.', reps: 10, perSide: true),
      WarmupMove('Círculos de cadera', 'Manos en la cintura, dibuja círculos amplios con la cadera en ambos sentidos.', seconds: 20),
      WarmupMove('Sentadilla sin peso', 'Pies al ancho de hombros, baja con el pecho arriba y las rodillas siguiendo la punta de los pies.', reps: 12),
      WarmupMove('Zancada con giro', 'Da un paso largo, baja y gira el tronco hacia la pierna de adelante.', reps: 6, perSide: true),
      WarmupMove('Puente de glúteo', 'Boca arriba, rodillas dobladas. Sube la cadera apretando glúteos y baja lento.', reps: 12),
      WarmupMove('Elevación de talones', 'De pie, sube a puntillas y baja controlado.', reps: 15),
    ],
  ),
  Warmup(
    id: 'full',
    title: 'Cuerpo completo',
    subtitle: 'Para rutinas de todo el cuerpo o si tienes poco tiempo',
    group: 'body',
    icon: Icons.accessibility_new,
    moves: [
      WarmupMove('Jumping jacks suaves', 'Abre y cierra piernas y brazos a ritmo cómodo. Sin saltar: paso lateral.', seconds: 40),
      WarmupMove('Círculos de brazos', 'Hacia adelante y hacia atrás, de pequeños a grandes.', seconds: 30),
      WarmupMove('Sentadilla con brazos arriba', 'Baja en sentadilla y al subir estira los brazos por encima de la cabeza.', reps: 10),
      WarmupMove('Gato-camello', 'En cuatro apoyos, redondea la espalda y luego húndela, siguiendo la respiración.', reps: 8),
      WarmupMove('El mejor estiramiento del mundo', 'Zancada profunda, mano al suelo y el otro brazo al techo girando el tronco.', reps: 5, perSide: true),
      WarmupMove('Inchworm', 'De pie, baja las manos al suelo, camina con ellas hasta plancha y vuelve.', reps: 5),
      WarmupMove('Puente de glúteo', 'Boca arriba, sube la cadera apretando glúteos.', reps: 10),
    ],
  ),
  Warmup(
    id: 'run',
    title: 'Antes de correr',
    subtitle: 'Movilidad, técnica de carrera y aceleraciones',
    group: 'sport',
    icon: Icons.directions_run,
    moves: [
      WarmupMove('Trote muy suave', 'Trota tan suave que puedas hablar sin esfuerzo. También vale caminar rápido.', seconds: 180),
      WarmupMove('Balanceo de pierna adelante-atrás', 'Apóyate en algo y balancea la pierna estirada, cada vez más alto.', reps: 10, perSide: true),
      WarmupMove('Balanceo lateral de pierna', 'De frente a un apoyo, balancea la pierna de lado a lado.', reps: 10, perSide: true),
      WarmupMove('Zancadas caminando', 'Paso largo, baja la rodilla de atrás cerca del suelo y avanza con la otra pierna.', reps: 6, perSide: true),
      WarmupMove('Skipping bajo', 'Pasos cortos y rápidos sobre la punta del pie, rodillas un poco arriba.', seconds: 20),
      WarmupMove('Talones al glúteo', 'Trota llevando los talones hacia el glúteo, rápido y relajado.', seconds: 20),
      WarmupMove('Desplazamiento lateral', 'Pasos laterales sin cruzar los pies, 10 m a cada lado.', seconds: 20),
      WarmupMove('Aceleraciones', '3 aceleraciones de 15-20 s subiendo hasta ritmo rápido, sin esprintar. Vuelve caminando entre cada una.', reps: 3),
    ],
  ),
  Warmup(
    id: 'swim',
    title: 'Antes de nadar',
    subtitle: 'En seco para hombros y espalda, y luego en el agua',
    group: 'sport',
    icon: Icons.pool,
    moves: [
      WarmupMove('Círculos de brazos grandes', 'Brazos estirados, círculos amplios hacia adelante y hacia atrás.', seconds: 30),
      WarmupMove('Crol en seco', 'Inclínate un poco y simula la brazada de crol alternando brazos, con el codo alto.', seconds: 30),
      WarmupMove('Molino de brazos', 'Un brazo gira hacia adelante y el otro hacia atrás a la vez. Cambia de sentido.', seconds: 30),
      WarmupMove('Abrir y cerrar brazos', 'Abre los brazos atrás sacando pecho y crúzalos delante.', seconds: 20),
      WarmupMove('Inclinación lateral', 'Brazo por encima de la cabeza, inclínate hacia el lado contrario sintiendo el costado.', reps: 6, perSide: true),
      WarmupMove('Rotación de tronco', 'Pies fijos, gira el tronco de lado a lado dejando que los brazos sigan.', seconds: 30),
      WarmupMove('Patada en seco', 'Apóyate y balancea la pierna estirada desde la cadera, tobillo suelto.', reps: 10, perSide: true),
      WarmupMove('Tobillos', 'Círculos con cada tobillo y punta-talón. Ayuda a la patada.', seconds: 20),
      WarmupMove('En el agua: nado suave', 'Nada suave variando estilos y respirando cada 3 brazadas.', detail: '200 m suave'),
    ],
  ),
  Warmup(
    id: 'ride',
    title: 'Antes de la bici',
    subtitle: 'Cadera y espalda en seco, y luego pedaleo progresivo',
    group: 'sport',
    icon: Icons.directions_bike,
    moves: [
      WarmupMove('Círculos de cadera', 'Manos en la cintura, círculos amplios en ambos sentidos.', seconds: 20),
      WarmupMove('Balanceo de pierna adelante-atrás', 'Apóyate en la bici y balancea la pierna estirada.', reps: 10, perSide: true),
      WarmupMove('Sentadilla sin peso', 'Baja con el pecho arriba y las rodillas siguiendo la punta de los pies.', reps: 10),
      WarmupMove('Gato-camello', 'En cuatro apoyos, redondea la espalda y luego húndela. Prepara la postura sobre la bici.', reps: 8),
      WarmupMove('Cuello y hombros', 'Gira el cuello lento de lado a lado y rota los hombros hacia atrás.', seconds: 20),
      WarmupMove('Pedaleo suave', 'Desarrollo ligero, cadencia cómoda (85-90 rpm). Que puedas hablar.', seconds: 300),
      WarmupMove('Cadencia alta', '3 veces 30 s de cadencia alta (100+ rpm) con 30 s suave entre cada una.', reps: 3),
    ],
  ),
];

Warmup warmupById(String id) => warmups.firstWhere((w) => w.id == id, orElse: () => warmups.first);

/// Calentamiento del deporte de una rutina de resistencia (trail = correr).
Warmup warmupForSport(String sport) => warmupById(switch (sport) {
      'swim' => 'swim',
      'ride' => 'ride',
      _ => 'run',
    });

const _legWords = [
  'sentadilla', 'squat', 'prensa', 'zancada', 'lunge', 'peso muerto', 'deadlift', 'pierna', 'leg', 'femoral',
  'cuadricep', 'gemelo', 'pantorrilla', 'calf', 'hip thrust', 'gluteo', 'glute', 'bulgara', 'step up', 'aductor', 'abductor',
];
const _upperWords = [
  'press', 'banca', 'bench', 'remo', 'row', 'curl', 'bicep', 'tricep', 'hombro', 'shoulder', 'militar', 'dominada', 'pull',
  'jalon', 'pecho', 'chest', 'fondos', 'dip', 'apertura', 'fly', 'elevacion lateral', 'lateral raise', 'flexion', 'push',
];

String _plain(String s) => s
    .toLowerCase()
    .replaceAll('á', 'a')
    .replaceAll('é', 'e')
    .replaceAll('í', 'i')
    .replaceAll('ó', 'o')
    .replaceAll('ú', 'u');

/// Calentamiento sugerido para una rutina de gimnasio según los nombres de sus
/// ejercicios: piernas, tren superior o cuerpo completo.
Warmup suggestWarmupFor(Iterable<String> exerciseNames) {
  var legs = 0;
  var upper = 0;
  for (final raw in exerciseNames) {
    final n = _plain(raw);
    // "press de pierna" es pierna, no tren superior.
    if (_legWords.any(n.contains)) {
      legs++;
    } else if (_upperWords.any(n.contains)) {
      upper++;
    }
  }
  if (legs == 0 && upper == 0) return warmupById('full');
  if (legs > 0 && upper > 0) {
    final total = legs + upper;
    if (legs / total >= 0.75) return warmupById('lower');
    if (upper / total >= 0.75) return warmupById('upper');
    return warmupById('full');
  }
  return warmupById(legs > 0 ? 'lower' : 'upper');
}
