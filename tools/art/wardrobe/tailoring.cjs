// Fittings in the registered 1024 × 1536 coordinates of armour.cjs. Each
// contour follows a physical edge of the garment. The underlying body keeps
// its shoulders, arms, calves, posture and lighting when a slot changes.
const {ImageData, Path2D} = require('@napi-rs/canvas');
const {painting, abbeyLining} = require('./armour.cjs');

const cuts = {
  one: {
    // The guard painting exposes both shoulder seams above the breast stripe.
    jerkin: `M319 298 Q324 288 340 290 L410 256 Q413 253 416 256
      C409 276 435 309 485 315 Q494 317 504 315 C547 313 578 282 575 258
      Q585 254 592 265 L670 290 Q684 292 686 306
      Q675 300 665 328 Q638 393 649 451 L659 476
      L637 552 L659 653 Q655 657 643 660 Q591 678 536 683
      Q528 682 525 669 L475 669 Q473 684 461 685 Q409 681 345 662
      L330 615 L341 478 Q357 440 348 366 Q338 307 319 298Z`,
    hood: `M280 0H733V309L708 316Q696 305 690 306
      C653 341 624 370 541 376Q531 377 527 369L500 314H486
      Q466 361 453 375Q446 379 410 372Q343 359 307 313
      Q300 309 290 324L280 310Z`,
    face: `M383 188Q388 161 422 130Q476 67 519 73
      Q572 75 593 146Q611 190 577 218Q516 257 497 279L479 279
      Q466 262 424 243Q378 224 383 188Z`,
    cowl: `M211 0H791V399L737 410Q730 385 728 371
      C706 370 691 389 668 386C639 382 612 439 534 423
      L531 407L512 410L508 392L509 361L499 327L490 392
      L478 395L477 414Q414 433 365 395
      C342 380 339 383 320 383Q301 382 276 365
      Q266 359 262 361L258 408H211Z`,
    grips: `M147 722Q196 701 228 714L247 722L282 843V882H141Z
      M709 725Q752 707 783 708Q810 708 838 727V882H709Z`,
    wraps: `M144 709Q192 681 237 695Q255 701 266 716L284 888H140Z
      M701 742L735 707Q770 674 834 701L847 890H705Z`,
    wrists: 'M135 736H283V920H135Z M718 736H850V920H718Z',
    waist: `M351 667Q419 679 458 686Q470 688 475 670L522 670
      Q527 685 539 684Q603 674 644 658L706 785L710 873
      L742 987L734 1049Q677 1095 571 1086L505 1054L412 1088
      Q353 1098 270 1063L249 951L282 856L301 739Z`,
    // The upper edge sits on the abdomen, behind the hem of the jerkin.
    band: 'M356 599Q498 636 639 599',
    belt: [350, 599, 645, 690],
    linen: `M287 605Q498 645 707 605L760 990L749 1024
      L571 1024L565 1130H414L420 1025L305 1022L286 1050H238L278 863Z`,
    boots: `M218 1154L263 1170L261 1179Q307 1194 383 1180
      L383 1171L414 1163L421 1536H144Z
      M564 1150L607 1174L603 1180Q655 1192 725 1178L723 1164
      L759 1153L839 1536H593Z`,
    ankles: 'M136 1194H836V1536H136Z',
  },
  two: {
    jerkin: `M199 302L199 294L286 261
      Q287 307 352 318L375 315Q433 311 456 249L543 270Q561 275 560 283
      Q541 272 525 323Q510 376 534 411L541 436L530 557L561 615
      Q498 645 419 659Q409 660 405 646L364 646Q361 661 349 660
      Q274 649 241 625L229 522L221 465Q236 446 221 399Q224 320 199 302Z`,
    hood: `M132 0H636V271L587 291Q574 273 563 280
      C524 316 489 353 413 371Q407 371 399 361L372 318L348 318
      Q326 369 311 378C260 375 206 341 186 311L175 320H132Z`,
    face: `M243 195Q245 170 297 109Q351 50 405 83
      Q446 97 461 171Q468 204 444 221L383 263L369 284H346
      Q323 260 275 240Q244 224 243 195Z`,
    cowl: `M90 0H686V325L634 355Q627 312 609 310
      C560 301 526 353 494 363Q480 369 448 373
      C428 377 394 399 376 397L373 366L365 328L358 390L357 396
      Q342 396 309 383C288 369 278 395 238 385
      C215 379 189 341 160 345Q153 353 149 391H90Z`,
    // Oak-coloured bindings and fingertips run right over the cloth. Avoid
    // borrowing either the breeches at the low thumb or the breast panel.
    grips: `M95 663Q126 589 175 604Q189 608 196 628
      Q229 625 243 650Q251 650 265 667Q278 684 264 693
      Q259 705 249 707Q243 716 235 716Q230 729 218 730
      Q208 742 192 738L149 727Z
      M487 417Q491 405 507 409Q531 401 548 424Q560 431 568 460
      L600 464Q633 484 599 535L582 544L528 527
      Q493 522 467 493Q448 481 459 467
      Q458 456 470 448Q467 435 482 429Q481 421 487 417Z`,
    wraps: `M106 660Q128 596 175 602Q188 604 197 629
      Q211 662 239 665L262 666Q279 665 279 682Q280 691 269 699
      Q261 719 247 723Q237 734 226 735Q217 749 196 744L165 738Z
      M483 423Q499 403 522 414Q545 419 563 444
      Q577 459 608 462L624 470Q641 519 600 564L579 562
      L531 540Q494 535 471 509Q449 493 458 479Q452 467 463 459
      Q460 446 470 443Q469 430 483 423Z`,
    waist: `M208 743Q247 722 265 698Q277 684 274 646
      Q307 656 353 661Q361 660 364 648L403 648
      Q407 661 418 660Q482 656 548 626
      L751 820L714 1055Q631 1076 538 1115L467 1093L379 1051
      L263 1103Q184 1117 118 1064L93 939Z`,
    band: 'M258 597Q380 636 540 581',
    belt: [241, 581, 550, 666],
    linen: `M242 603Q380 643 570 588L723 969L699 1036L537 1054
      L531 1118L272 1118L265 1034L113 1009L151 810Z`,
    boots: `M63 1154L109 1169L107 1182Q146 1205 220 1196
      L221 1184L256 1187L240 1536H0V1273Z
      M525 1189L566 1203Q622 1214 692 1188L692 1179L727 1170
      L821 1536H513Z`,
    ankles: 'M0 1216H828V1536H0Z',
  },
};

module.exports = async function ({pose, paint, drawing, source}) {
  const two = pose === 'two';
  const cut = cuts[pose];
  const leather = await painting(pose, 'leather');
  const abbey = await painting(pose, 'abbey');
  const guard = await painting(pose, 'guard-jerkin');
  const key = id => 'kit/' + pose + '-' + id;

  function plate(pixels, matte) {
    const g = drawing();
    const rgba = matte ? pixels.map((c, i) => matte[i] ? c : 0) : pixels;
    g.putImageData(new ImageData(new Uint8ClampedArray(rgba.buffer), 1024, 1536), 0, 0);
    return g.canvas;
  }

  function trim(image, path) {
    const out = drawing();
    out.clip(new Path2D(path));
    out.drawImage(image, 0, 0);
    return out;
  }

  // Cast the lip onto the figure only. A transparent margin should never
  // carry a baked dark fringe around the outside of an arm or boot.
  function contact(layer, dx, dy) {
    const g = drawing();
    g.drawImage(layer.canvas, dx, dy);
    g.globalCompositeOperation = 'source-in';
    g.fillStyle = '#281006';
    g.fillRect(0, 0, 1024, 1536);
    g.globalCompositeOperation = 'destination-in';
    g.drawImage(source, 0, 0);
    const out = drawing();
    out.filter = 'blur(3px)';
    out.globalAlpha = .45;
    out.drawImage(g.canvas, 0, 0);
    out.filter = 'none';
    out.globalAlpha = 1;
    out.drawImage(layer.canvas, 0, 0);
    return out;
  }

  function remove(id, path) {
    const g = drawing();
    g.fill(new Path2D(path));
    return paint(key(id) + '-cut', g);
  }

  // The gripping hand conceals a different amount of leather with every
  // glove. Continue the same breast stripe, side seam and shadow behind it
  // from the open side of the one-handed sitting.
  const coat = plate(guard.pixels);
  if (two) {
    const panel = plate((await painting('one', 'guard-jerkin')).pixels);
    const g = coat.getContext('2d');
    g.save();
    g.clip(new Path2D('M444 417L503 402L540 415L543 530L525 543L449 506Z'));
    g.translate(362, 408);
    g.transform(1.15, -.20, .05, 1, 0, 0);
    g.drawImage(panel, -500, -408);
    g.restore();
  }
  const jerkin = contact(trim(coat, cut.jerkin), 3, 6);

  const leatherArt = plate(leather.pixels);
  const abbeyArt = plate(abbey.pixels);
  const other = plate((await painting(pose, 'rook-leather')).pixels);
  // Use only the face within the lining. In particular the hood, clasp
  // and shoulders come from one garment on both wearers.
  const lined = drawing();
  lined.drawImage(leatherArt, 0, 0);
  lined.clip(new Path2D(cut.face));
  lined.drawImage(other, 0, 0);

  function hood(id, player, rook, path) {
    return {
      layer: paint(key(id), contact(trim(player, path), 2, 9)),
      rival: paint(key(id) + '-Rook', contact(trim(rook, path), 2, 9)),
    };
  }

  function hands(id, art, path, glove) {
    const wrapped = trim(art, path);
    const front = trim(plate(glove.pixels, glove.fingers), path);
    return {
      layer: paint(key(id), contact(wrapped, 2, 4), .75),
      over: paint(key(id) + '-fingers', front, .75),
      // The closed hands overlap the chest and linen in guard. Removing
      // them there would punch holes through the body under the same fist.
      erase: two ? undefined : remove(id, cut.wrists),
    };
  }

  // The leather master hides the top of the breeches beneath the jerkin.
  // Continue the leather grain to the waist with a second folded edge.
  // The knot and its hanging ends always belong to the trousers.
  const pants = drawing();
  const [left, top, right, bottom] = cut.belt;
  const edge = new Path2D(cut.band);
  pants.save();
  pants.clip(new Path2D(cut.band + (two
    ? 'Q546 586 548 611L550 666H241Q243 616 258 597Z'
    : 'Q646 630 640 690H353Q348 639 356 599Z')));
  const w = right - left, h = bottom - top;
  pants.drawImage(leatherArt, two ? 229 : 321, 869, two ? 125 : 137, 70, left, top, w, h);
  const fold = pants.createLinearGradient(0, top, 0, bottom);
  fold.addColorStop(0, 'rgba(214,142,77,.18)');
  fold.addColorStop(.3, 'rgba(62,18,8,.23)');
  fold.addColorStop(.9, 'rgba(32,13,4,.57)');
  pants.fillStyle = fold;
  pants.fillRect(left, top, w, h);
  pants.strokeStyle = '#35190e';
  pants.lineWidth = 10;
  pants.stroke(edge);
  pants.translate(0, 3);
  pants.lineWidth = 3;
  pants.strokeStyle = '#ae7047';
  pants.stroke(edge);
  pants.translate(0, 10);
  pants.setLineDash([7, 6]);
  pants.lineWidth = 2;
  pants.strokeStyle = '#c08956';
  pants.stroke(edge);
  pants.restore();
  if (two) {
    // Finish the far hip beneath the clenched fist. The dyed grain and the
    // edge of the side seam continue from the same leg, under the low grip.
    pants.save();
    pants.clip(new Path2D('M244 649Q234 697 207 759L281 715L294 655Z'));
    pants.drawImage(leatherArt, 222, 737, 84, 110, 204, 647, 90, 115);
    pants.restore();
  }
  pants.drawImage(trim(leatherArt, cut.waist).canvas, 0, 0);

  return {
    leather_jerkin: {layer: paint(key('leather_jerkin'), jerkin)},
    leather_hood: hood('leather_hood', leatherArt, lined.canvas, cut.hood),
    abbey_cowl: hood('abbey_cowl', abbeyArt, plate(await abbeyLining(pose, abbey)), cut.cowl),
    leather_palm_guards: hands('leather_palm_guards', leatherArt, cut.grips, leather),
    abbey_handwraps: hands('abbey_handwraps', abbeyArt, cut.wraps, abbey),
    leather_leggings: {
      layer: paint(key('leather_leggings'), contact(pants, 1, 6)),
      erase: remove('leather_leggings', cut.linen),
    },
    wayfarer_boots: {
      layer: paint(key('wayfarer_boots'), contact(trim(leatherArt, cut.boots), 1, -4)),
      erase: remove('wayfarer_boots', cut.ankles),
    },
  };
};
