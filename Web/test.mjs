// What the shared browser test (BBCGameKit/Web/test.mjs) needs to know about this game.
export default {
  // How far Trogg must have walked, in the game's units.
  stepRight: 40, stickRight: 50,
  // F8 offers only KEYS and JOYSTICK.
  mouse: false,
  // A monster on each side, for the yo-yo.
  beforeFiring: 'webGame.game.test_set(6, 0); webGame.game.test_set(2, 0)',
  // On the longest ledge, before pausing (he can't while falling) and before the stick, which needs him not to be using the yo-yo.
  steady: 'webGame.game.test_set(6, 0)',
  stickAlone: true,
  // Before the last life is lost, so that the game asks for initials.
  goodScore: 'webGame.game.test_set(0, 20000); webGame.game.test_set(1, 0)',
  // Every frame of the forty minutes: up and down, monsters, balloons and daggers, the light going out, and later and later stages.
  keepGoing: `if (g.test_state(4) === 1) {
    if (i % 200 === 60) { g.game_key(i % 400 === 60 ? 126 : 125, 1, 0); }
    if (i % 200 === 140) { g.game_key(126, 0, 0); g.game_key(125, 0, 0); }
    if (i % 300 === 150) g.test_set(2, 0);
    if (i % 400 === 250) g.test_set(4, 0);
    if (i % 2500 === 1200) g.test_set(3, 1 + (i / 2500 | 0) % 24);
    if (i % 5000 === 2000) g.test_set(5, 0);
    if (i % 9000 === 8000) { g.test_set(0, 9000); g.test_set(1, 0); }
  }`,
};
