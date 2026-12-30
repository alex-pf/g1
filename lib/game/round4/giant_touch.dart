/// Распознавание жеста по хрупкому гиганту — issue #19, `docs/round4.md`,
/// раздел «Гигант».
///
/// Чистый классификатор без UI и контроллеров: по последовательности
/// точек касания (позиция + монотонное время) решает, что делает палец —
/// ещё не распознан (pending), плавно ведёт гиганта (guide) или наносит
/// резкий удар (strike). Скорость считается по опоре — последней точке
/// не моложе 50 мс, а при её отсутствии — по точке нажатия, поэтому
/// короткий рывок после ведения тоже даёт strike, а вердикт guide
/// никогда не фиксируется.
library;

import 'dart:ui' show Offset;

/// Вердикт распознавания жеста по хрупкому гиганту.
///
/// Жест ещё не распознан / плавное ведение / резкий удар. Вердикт
/// не фиксируется: пока движение не превысило порог [GiantTouchConfig.movementThresholdPt],
/// классификатор возвращает [GiantTouchVerdict.pending], а после — каждый
/// вызов [GiantTouchTracker.addSample] заново сравнивает текущую скорость
/// с порогом удара, поэтому рывок после ведения даёт [GiantTouchVerdict.strike].
enum GiantTouchVerdict { pending, guide, strike }

/// Конфигурация распознавания жеста по хрупкому гиганту.
///
/// Значения — начальная настройка, проверяется на планшете; порог удара
/// включительно: скорость ровно 900 pt/с считается ударом (45 pt за 50 мс
/// дают ровно 900 при порядке операций из [GiantTouchTracker.addSample]).
abstract final class GiantTouchConfig {
  /// Порог резкого удара, pt/с (включительно).
  static const double strikeSpeedPtPerSec = 900;

  /// Окно поиска опоры для расчёта скорости: последняя точка не моложе
  /// этого возраста, иначе — точка нажатия.
  static const Duration speedWindow = Duration(milliseconds: 50);

  /// Минимальный прошедший интервал для расчёта скорости, мс.
  ///
  /// Нулевые и отрицательные elapsed (одинаковые или «переезжающие назад»
  /// метки времени) подменяются этим значением, чтобы не делить на ноль
  /// и не получать бесконечную скорость на неподвижном касании.
  static const Duration minElapsed = Duration(milliseconds: 16);

  /// Порог смещения от точки нажатия, pt.
  ///
  /// Совпадает с swipeThresholdPx экрана: пока палец не ушёл от точки
  /// нажатия дальше этого расстояния, жест считается ещё не распознанным.
  static const double movementThresholdPt = 12;

  /// Минимальный шаг движения, при котором обновляется направление, pt.
  static const double minDirectionStepPt = 1;
}

/// Одна запись в истории касания: позиция и монотонное время.
class _Sample {
  _Sample({required this.position, required this.time});

  final Offset position;
  final Duration time;
}

/// Чистый распознаватель жеста по хрупкому гиганту (без UI и контроллеров).
///
/// Хранит точку нажатия, историю точек и последнее посчитанное направление.
/// Классифицирует каждый новый отсчёт [addSample] по правилам issue #19:
/// короткое резкое движение — [GiantTouchVerdict.strike] (гигант раскалывается
/// на 3–4 осколка), плавное ведение — [GiantTouchVerdict.guide] (траектория
/// меняется без разрушения), нажатие без движения — [GiantTouchVerdict.pending].
class GiantTouchTracker {
  /// Создаёт трекер по первому касанию.
  ///
  /// [position] — точка нажатия, [timeStamp] — её монотонное время.
  /// Точка нажатия кладётся первой в приватный список отсчётов и служит
  /// опорой расчёта скорости, пока не появится точка не моложе
  /// [GiantTouchConfig.speedWindow].
  GiantTouchTracker({required Offset position, required Duration timeStamp})
      : downPosition = position,
        downTime = timeStamp {
    _samples.add(_Sample(position: position, time: timeStamp));
  }

  /// Точка нажатия, pt. Публичная, не меняется после создания.
  final Offset downPosition;

  /// Время нажатия, монотонные часы. Публичное, не меняется после создания.
  final Duration downTime;

  /// Последняя посчитанная скорость, pt/с. Изначально 0.
  double get speedPtPerSec => _speedPtPerSec;
  double _speedPtPerSec = 0;

  /// Единичный вектор последнего значимого движения. Изначально Offset.zero.
  ///
  /// Обновляется только при шаге не меньше [GiantTouchConfig.minDirectionStepPt];
  /// пока шагов не было — нулевой, что отличает «ещё не двигался» от
  /// «двигался в известную сторону».
  Offset get direction => _direction;
  Offset _direction = Offset.zero;

  /// История отсчётов: первый элемент — текущая опора расчёта скорости
  /// (последняя точка не моложе [GiantTouchConfig.speedWindow] либо точка
  /// нажатия), последний — последний добавленный отсчёт.
  final List<_Sample> _samples = [];

  /// Жест распознан: палец ушёл от точки нажатия не меньше
  /// [GiantTouchConfig.movementThresholdPt]. Флаг не сбрасывается.
  bool _classified = false;

  /// Классифицирует новый отсчёт касания.
  ///
  /// [position] — текущая позиция пальца, [timeStamp] — её монотонное время.
  ///
  /// Порядок (см. issue #19, раздел «Гигант»):
  /// 1. Опора — последняя из прежних точек с возрастом не меньше 50 мс,
  ///    а если такой нет — точка нажатия: из начала списка выбрасываются
  ///    все точки, у которых следующая за ними уже старше окна скорости;
  ///    первой остаётся самая свежая годная опора. Затем новая точка
  ///    дописывается в конец.
  /// 2. Скорость = длина смещения от опоры * 1000000 / elapsed.inMicroseconds,
  ///    где elapsed при значении меньше [GiantTouchConfig.minElapsed]
  ///    (включая ноль и отрицательные) подменяется на minElapsed. Именно
  ///    этот порядок: 45 pt за 50 мс дают ровно 900.
  /// 3. Если смещение от точки нажатия >= [GiantTouchConfig.movementThresholdPt],
  ///    ставится флаг _classified; он больше не сбрасывается.
  /// 4. Пока флага нет — [GiantTouchVerdict.pending] (нажатие без движения
  ///    всегда pending).
  /// 5. Направление: при шаге от опоры >= [GiantTouchConfig.minDirectionStepPt]
  ///    — нормированный вектор шага; иначе, если направление ещё нулевое, —
  ///    нормированный вектор от точки нажатия к текущей позиции (если его
  ///    длина > 1e-6); иначе прежнее направление.
  /// 6. [GiantTouchVerdict.strike] при скорости >= порога удара включительно,
  ///    иначе [GiantTouchVerdict.guide]. Вердикт guide не фиксируется:
  ///    следующий отсчёт с высокой скоростью снова вернёт strike.
  GiantTouchVerdict addSample(Offset position, Duration timeStamp) {
    // 1. Опора: выбрасываем начала списка, пока следующая точка уже старше
    // окна скорости — первой остаётся последняя точка не моложе 50 мс,
    // а если таких нет — точка нажатия.
    while (_samples.length >= 2 &&
        timeStamp - _samples[1].time >= GiantTouchConfig.speedWindow) {
      _samples.removeAt(0);
    }
    final reference = _samples.first;
    _samples.add(_Sample(position: position, time: timeStamp));

    // 2. Скорость: смещение от опоры за elapsed (не меньше minElapsed).
    final delta = position - reference.position;
    var elapsed = timeStamp - reference.time;
    if (elapsed < GiantTouchConfig.minElapsed) {
      elapsed = GiantTouchConfig.minElapsed;
    }
    _speedPtPerSec = delta.distance * 1000000 / elapsed.inMicroseconds;

    // 3. Флаг распознавания: палец ушёл от точки нажатия за порог экрана.
    if ((position - downPosition).distance >= GiantTouchConfig.movementThresholdPt) {
      _classified = true;
    }

    // 4. До порога — жест ещё не распознан; нажатие без движения всегда pending.
    if (!_classified) {
      return GiantTouchVerdict.pending;
    }

    // 5. Направление последнего значимого движения.
    if (delta.distance >= GiantTouchConfig.minDirectionStepPt) {
      _direction = delta / delta.distance;
    } else if (_direction == Offset.zero) {
      final fromDown = position - downPosition;
      final length = fromDown.distance;
      if (length > 1e-6) {
        _direction = fromDown / length;
      }
    }

    // 6. Рывок после ведения тоже даёт strike: вердикт не фиксируется.
    return _speedPtPerSec >= GiantTouchConfig.strikeSpeedPtPerSec
        ? GiantTouchVerdict.strike
        : GiantTouchVerdict.guide;
  }
}
