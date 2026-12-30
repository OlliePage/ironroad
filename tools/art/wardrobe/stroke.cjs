// Art coordinates before mirroring. The slide moves under a fixed footboard.
// A little bend at the catch, legs first, then the shoulders swing through,
// then the arms draw in. Send the hands away before sliding back.
const { sin, cos, PI } = Math;
const socket = [-16, -81];
function stroke(f) {
  const drive = f <= 0.43;
  const t = drive ? f / 0.43 : (1 - f) / 0.57;
  const ease = (a, b) => 0.5 - 0.5 * cos(PI * Math.max(0, Math.min(1, (t - a) / (b - a))));
  const legs = drive ? ease(0, 0.76) : ease(0, 0.65);
  const swing = drive ? ease(0.2, 0.89) : ease(0.22, 0.84);
  const pull = drive ? ease(0.48, 1) : ease(0.57, 1);
  const hip = [394 - 60 * legs, 316];
  const turn = 0.245 - 0.49 * swing;
  // The midpoint of the upright atlas armhole is (125, 308) in its
  // 322 px crop. All fittings use this same local socket and turn.
  const at = (x, y) => [hip[0] + x * cos(turn) - y * sin(turn), hip[1] + x * sin(turn) + y * cos(turn)];
  const shoulder = at(...socket);
  const head = at(-6, -132);
  const lift = drive ? 0 : sin(PI * t);
  // As the wrists drop on recovery, shorten the reach along the river
  // instead of stretching the bones past full extension.
  const height = 250 + 27 * lift;
  const reach = Math.sqrt(128 ** 2 - (height - shoulder[1]) ** 2);
  const grip = [shoulder[0] + Math.min(reach, 124 - 76 * pull), height];
  return { hip, turn, shoulder, head, grip, lock: [406, 302] };
}
module.exports = { stroke, socket };
