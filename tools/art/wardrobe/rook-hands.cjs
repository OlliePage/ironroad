// The wrist buckles, knuckles and fingertips in the two Rook paintings.
// In the guard both fists overlap real cloth: the general hand boxes
// would colour a corner of his trousers and part of his shirt.
const one = {
  cuffs: 'M164 744 Q181 708 224 715 Q248 718 256 734 L248 773 Q216 740 179 771Z ' +
    'M744 740 Q768 703 807 714 Q826 720 839 751 L827 773 Q798 739 755 768Z',
  gloves: 'M164 744 Q181 708 224 715 Q248 718 256 734 L288 850 L270 881 H155Z ' +
    'M744 740 Q768 703 807 714 Q826 720 839 751 L843 881 H707 L707 791Z',
};
const lowFist = 'Q227 639 236 636 Q246 633 255 646 L274 665 ' +
  'Q285 678 278 692 Q276 701 266 703 Q265 713 249 718 ' +
  'Q245 731 228 731 Q222 741 200 737 L157 715Z';
const highFist = 'M460 475 Q461 470 467 470 Q464 457 478 452 ' +
  'Q476 437 492 436 Q491 424 498 421 Q497 414 515 416 ' +
  'Q524 410 539 421 L557 441 Q564 450 565 464';
const two = {
  cuffs: 'M116 672 Q133 611 178 609 Q192 610 211 639 Q168 644 163 692 L129 686Z ' +
    'M565 464 Q583 469 604 469 Q631 489 597 545 L572 544 Q540 539 536 527 Q580 515 565 464Z',
  gloves: 'M116 672 Q133 611 178 609 Q192 610 211 639 ' + lowFist + ' ' +
    highFist + ' Q583 469 604 469 Q631 489 597 545 L572 544 ' +
    'Q540 539 536 527 Q499 526 482 508 Q453 486 460 475Z',
  fingers: 'M157 681 Q173 642 211 639 ' + lowFist + ' ' +
    highFist + ' Q577 484 564 509 Q551 531 525 525 Q494 524 477 503 Q456 486 460 475Z',
};

module.exports = function ({pose, rook, id, key, paint, clipped, glove, fingerPath}) {
  const outline = pose === 'two' ? two : one;
  const short = /wrist|bracers|palm/.test(id);
  const hand = glove(id, rook, pose, short ? outline.cuffs : outline.gloves);
  // Restore only the part in front of the shaft, including uncovered skin
  // where a short cuff leaves Rook's own fingers visible.
  const held = clipped(rook, outline.fingers ?? fingerPath);
  held.globalCompositeOperation = 'source-atop';
  held.drawImage(hand.canvas, 0, 0);
  return {
    layer: paint(key + '-Rook', hand, .65),
    over: paint(key + '-Rook-fingers', held, .75),
  };
};
