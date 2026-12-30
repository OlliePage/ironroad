// Art coordinates before mirroring. The slide moves under a fixed footboard.
// A little bend at the catch, legs first, then the shoulders swing through,
// then the arms draw in. Send the hands away before sliding back.
const { sin, cos, PI } = Math;
function stroke(f) {
  const drive = f <= 0.43;
  const t = drive ? f / 0.43 : (1 - f) / 0.57;
  const ease = (a, b) => 0.5 - 0.5 * cos(PI * Math.max(0, Math.min(1, (t - a) / (b - a))));
  const legs = drive ? ease(0, 0.76) : ease(0, 0.65);
  const swing = drive ? ease(0.2, 0.89) : ease(0.22, 0.84);
  const pull = drive ? ease(0.48, 1) : ease(0.57, 1);
  const hip = [394 - 60 * legs, 316];
  const turn = 0.245 - 0.49 * swing;
  const shoulder = [hip[0] + 96 * sin(turn) - 13 * cos(turn), hip[1] - 96 * cos(turn) - 13 * sin(turn)];
  const lift = drive ? 0 : sin(PI * t);
  const grip = [shoulder[0] + 116 - 70 * pull, 250 + 27 * lift];
  return { hip, turn, shoulder, grip, lock: [406, 302] };
}
module.exports = { stroke };
