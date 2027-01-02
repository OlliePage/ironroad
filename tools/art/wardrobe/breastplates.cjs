// Trace the actual seam lines of the registered armour. The arms, neck and
// space between the shoulder straps always belong to the current wearer.
const {ImageData, Path2D} = require('@napi-rs/canvas');
const {painting} = require('./armour.cjs');

const cuts = {
  one: {
    // The cheek pieces wrap around the face. Paint the wearer's own eyes
    // and jaw behind them, right up under the shadow of the metal band.
    opening: 'M414 99L558 83L568 140L556 209L541 226H452L420 204Z',
    neck: 'M436 204H564L552 231H443Z',
    guard: `M365 0H597V211L570 219Q561 243 555 239
      Q550 238 552 207L554 166Q564 156 564 128
      Q557 106 509 109Q459 111 431 127Q428 151 448 163
      L453 229Q454 244 443 239Q415 226 397 205H365Z`,
    plateHelm: `M380 0H610V209L570 211L565 208
      Q553 236 521 259Q486 248 447 214L442 210L438 214L407 195H380Z`,
    blackHelm: `M370 0H608V222L580 235L575 231L544 259L472 236
      L471 244Q450 243 441 231Q433 215 417 211L391 202H370Z`,
    harness: `M340 312Q340 293 345 282L398 259L415 260L427 317
      Q436 320 441 335Q499 349 552 335Q556 321 565 318L578 260
      L597 259L655 282L650 311Q665 316 651 353L642 390L635 396
      L620 541Q632 543 630 564L628 581L636 592L637 600L650 606
      L651 684Q626 699 573 710Q564 714 562 698L544 703L531 709
      L455 709L429 700Q426 714 418 711Q377 704 350 687L350 611
      L362 604L365 594L365 563Q366 549 374 546L355 396
      Q349 397 348 378L344 351Q334 326 340 312Z
      M409 379L431 539Q444 541 444 555L446 582Q445 598 429 601L432 609
      L445 609Q449 605 461 605L530 605Q538 605 544 610L565 608L564 598
      Q550 595 550 579L552 551Q552 542 563 538L580 381
      Q566 380 559 371Q546 372 519 386Q493 398 465 385L432 373Q421 380 409 379Z`,
    plate: `M359 283L370 275L371 265L411 250L427 248
      Q420 285 503 303Q580 286 578 248L601 250L641 266L640 274L653 280
      Q628 351 652 469L650 482L635 517L642 520L637 550L625 554
      L624 568L635 571L631 604L626 608L648 658L613 666L609 659
      L500 696L392 666L393 659L385 667L346 658L368 606L364 603
      L368 573L375 568L372 554L365 552L360 522L366 519L346 476
      Q366 353 359 283Z`,
    black: `M206 427V245L384 246L408 258L427 226L433 227
      Q423 260 501 288Q555 273 573 246L580 250L589 260L604 251H774V422
      Q740 417 709 436Q691 445 678 430L646 395L663 487L633 548L630 584
      L624 589L649 660Q630 673 595 684Q581 680 577 666L501 705L423 674
      Q420 684 409 684L345 662L375 588L367 584L364 551L370 549L336 486
      L353 397L328 432Q314 449 293 439Q242 421 234 435Z`,
  },
  two: {
    opening: 'M280 95L427 75L442 134L431 218L414 226H320L289 215Z',
    neck: 'M304 204H432L445 231H322Z',
    guard: `M224 0H477V208L449 218Q440 242 430 241L427 232
      L432 169Q444 147 438 128Q431 104 379 108Q331 110 301 130
      Q301 155 325 170L330 239Q328 255 311 248L258 209H224Z`,
    plateHelm: `M235 0H473V196L437 211L434 206Q420 240 395 260
      Q347 243 303 208L298 212L269 197H235Z`,
    blackHelm: `M233 0H474V207L435 208Q421 237 396 264
      Q339 247 305 218L270 197H233Z`,
    harness: `M230 308L234 281L280 258L304 254L312 318
      Q321 323 324 339Q369 354 423 332Q425 314 442 309
      Q447 275 469 243L486 242L535 258L539 269Q529 265 522 293
      L516 349Q510 375 507 377L502 545L514 555L514 584L506 592
      L535 591L548 599L553 682Q512 702 478 711Q466 713 462 698
      L436 709L355 710L336 705Q331 717 322 713L251 693L253 604
      L266 600L274 592L271 556L278 547L246 394L234 353Q224 335 230 308Z
      M295 383L324 542Q339 545 339 562L341 582Q340 596 330 597
      L332 611L341 610L351 605L435 604L447 610L453 608L452 598
      Q436 595 438 580L439 556L449 549L452 369Q438 368 432 363
      Q411 370 390 388Q376 400 354 390L317 377L295 383Z`,
    plate: `M229 282L240 274L244 265L277 247L297 240
      Q284 286 361 307Q430 284 446 226L469 234L507 242L513 251L528 258
      Q488 320 522 396L543 445L528 564L535 566L540 602L534 609L559 659
      L516 674L511 664L397 704L290 663L251 655L267 611L261 608L259 572
      L266 570L262 553L255 552L246 515L252 513L229 466Q234 381 229 282Z`,
    black: `M84 433V239L269 243L289 256L303 239Q301 281 362 295
      Q421 277 443 226L463 239L480 239L493 225H681V389L662 390
      Q650 378 616 391Q583 409 567 396L520 368L536 482L531 540
      L534 546L529 586L523 592L572 658L504 689Q487 694 479 679
      L397 711L324 681L312 684L256 657L275 593L269 590L268 554L274 553
      L242 489L230 477L237 400L205 432Q185 456 153 440Q129 426 111 444Z`,
  },
};

module.exports = async function (context) {
  const {pose, paint, drawing, source, rival} = context;
  const cut = cuts[pose];
  const two = pose === 'two';
  const key = id => 'kit/' + pose + '-' + id;
  async function master(stance, name) {
    const {pixels} = await painting(stance, name);
    const g = drawing();
    g.putImageData(new ImageData(new Uint8ClampedArray(pixels.buffer), 1024, 1536), 0, 0);
    return g.canvas;
  }
  function trim(image, path) {
    const g = drawing();
    g.clip(new Path2D(path), 'evenodd');
    g.drawImage(image, 0, 0);
    return g.canvas;
  }
  function contact(material, wearer, helmet = false, neck) {
    const lip = drawing();
    lip.filter = 'blur(4px)';
    lip.drawImage(material, 2, helmet ? 10 : 6);
    lip.filter = 'none';
    lip.globalCompositeOperation = 'source-in';
    lip.fillStyle = 'rgba(38,13,4,.58)';
    lip.fillRect(0, 0, 1024, 1536);
    lip.globalCompositeOperation = 'destination-in';
    lip.drawImage(wearer, 0, 0);
    const g = drawing();
    if (helmet) {
      // The guard exposes the wearer's face. A closed visor covers the
      // hair lower down, so continue its own shaded throat to the neck.
      g.save();
      if (helmet === 'guard') {
        const face = trim(wearer, cut.opening);
        g.drawImage(face, 0, 0);
        g.clip(new Path2D(cut.opening + ' M0 214H1024V290H0Z'));
      } else {
        g.drawImage(neck, 0, 0);
        g.clip(new Path2D('M0 214H1024V290H0Z'));
      }
      g.drawImage(lip.canvas, 0, 0);
      g.restore();
    } else {
      g.drawImage(lip.canvas, 0, 0);
    }
    g.drawImage(material, 0, 0);
    return g;
  }

  // In guard, the painter's gauntlets cross a strap or the bevel of the
  // breastplate and the lower one overlaps the hip. Continue the matching
  // unobscured panel from the other sitting, behind the real gripping hand.
  async function uncover(sheet, name, path, transform, hip, offset) {
    const panel = await master('one', name);
    const g = sheet.getContext('2d');
    function patch(area, matrix) {
      g.save();
      g.clip(new Path2D(area));
      g.transform(...matrix);
      g.drawImage(panel, 0, 0);
      g.restore();
    }
    patch(path, transform);
    patch(hip, [1, 0, 0, 1, ...offset]);
  }
  const harness = await master(pose, 'ironbound');
  const plate = await master(pose, 'plate');
  const black = await master(pose, 'blackiron');
  if (two) {
    // Sample the plain length of the strap below the shoulder buckle.
    await uncover(harness, 'ironbound', 'M445 420L487 405L518 401L513 540L440 540Z',
      [.92, 0, .09, 1, -117, -2], 'M237 625L275 620L285 683L272 708L233 702Z', [-96, 1]);
    await uncover(plate, 'plate', 'M437 413L502 399L548 421L539 539L477 540L440 497Z',
      [1.06, -.07, .085, 1, -199, 34], 'M227 638H290V682H237Z', [-94, -5]);
    // Leave the high edge and brass stud at (496, 400) intact. The
    // replacement starts on the dark face underneath that single stud.
    await uncover(black, 'blackiron', 'M438 440L480 416L496 406L515 408L542 434L541 535L466 533L432 482Z',
      [1.066, -.15, .03, 1.14, -178, 5], 'M239 639L280 639L290 677L236 682Z', [-89, -4]);
  }
  const guard = trim(harness, cut.guard);
  const layer = (id, image, path, helmet = false) => ({
    layer: paint(key(id), contact(trim(image, path), source, helmet, helmet && trim(image, cut.neck))),
  });
  return {
    ...await require('./surcoats.cjs')(context),
    strongmans_harness: layer('strongmans_harness', harness, cut.harness),
    plate_cuirass: layer('plate_cuirass', plate, cut.plate),
    blackiron_cuirass: layer('blackiron_cuirass', black, cut.black),
    ironbound_headguard: {
      layer: paint(key('ironbound_headguard'), contact(guard, source, 'guard')),
      rival: paint(key('ironbound_headguard') + '-Rook', contact(guard, rival, 'guard')),
    },
    plate_helm: layer('plate_helm', plate, cut.plateHelm, true),
    blackiron_helm: layer('blackiron_helm', black, cut.blackHelm, true),
  };
};
