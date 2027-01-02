// Inside surfaces of hanging cloaks. The catalogue is the outside view
// in pixel art. Trace the folds at portrait resolution and light the
// lining from the same left edge as the character. Coordinates on a
// 306 by 489 canvas, kept under the arm and clear of the ground.
const {Path2D} = require('@napi-rs/canvas');
const cloth={
  tattered_cape: ['#18120e','#483727','#775935','#80694c'],
  chalked_cape: ['#363436','#8d8578','#d7cfbd','#b48d5d'],
  cape_of_the_iron_bar: ['#0b0909','#2f2a27','#554739','#b89262'],
  cape_of_the_long_road: ['#0d130b','#283118','#595c2b','#b88942'],
  cape_of_the_still_hour: ['#070d1c','#152443','#36496e','#c89947'],
};

module.exports=function drapery(g,id) {
  const [dark,middle,ridge,braid]=cloth[id];
  const torn=id==='tattered_cape';
  const folds=[
    ['M71 0Q59 207 3 395Q22 393 33 420L148 380L173 0Z','M5 386Q19 386 29 398',0,71],
    ['M211 0Q246 258 303 394Q286 398 279 422L148 381L135 0Z','M251 408Q281 386 300 386',253,310],
    ['M92 0 Q95 203 25 420 Q51 419 65 449 L166 405 L162 0Z','M28 409 Q48 411 61 426',28,98],
    ['M197 0Q204 234 282 420Q251 426 242 451L148 420L165 0Z','M242 431Q255 414 277 411',208,285],
    ['M127 0 Q125 272 55 452 Q79 448 99 473L178 423L165 0Z','M60 442Q83 441 101 461',59,138],
    ['M179 0Q183 266 249 451Q219 450 202 475L121 410L123 0Z','M203 456Q220 438 242 442',164,247],
    ['M146 0Q128 355 95 473Q133 458 153 484 Q169 460 202 477 Q161 288 169 0Z',
      'M113 409L104 459Q132 451 153 473 Q166 454 191 464L179 388',94,202],
  ];
  if (torn) {
    g.clip(new Path2D('M0 0H306V394L278 400L256 422L228 390L234 436L192 463L184 448L173 471L156 459L144 358L123 462L96 443L83 457L50 443L52 398L38 425L0 400Z'));
  }
  // Follow the sweep of each fold back to its own point of suspension.
  for(const [profile,hem,a,b] of folds) {
    g.save();
    const panel=new Path2D(profile);
    g.clip(panel);
    for(let y=0;y<489;y++){
      const t=y/449, span=(b-a)*(.39+.61*t);
      const start=153+(a-153)*(.42+.58*t*t);
      const luster=g.createLinearGradient(start,0,start+span,0);
      for(const [x,c] of [[0,dark],[.17,middle],[.35,ridge],[.62,middle],[.95,dark],[1,dark]])
        luster.addColorStop(x,c);
      g.fillStyle=luster;
      g.fillRect(0,y,306,1);
    }
    g.strokeStyle='#170e0aa0';g.lineWidth=3;g.stroke(panel);
    if(!torn) {
      for (const [colour,w] of [['#100e0b',8],[braid,5],['#e7bb724f',2]]) {
        g.lineWidth=w;g.strokeStyle=colour;g.stroke(new Path2D(hem));
      }
    }
    g.restore();
  }
  // Low-contrast weave with deterministic fibres, including in the shade.
  g.globalCompositeOperation='source-atop';
  let seed=43;
  for(let j=0;j<489;j++)for(let i=0;i<306;i++){
    seed=(Math.imul(seed,1664525)+1013904223)>>>0;
    if(seed>0xe0000000||seed<0x20000000){
      g.fillStyle=seed>0xe0000000?'#ffedc70c':'#04030721';
      g.fillRect(i,j,1,1);
    }
  }
  g.globalCompositeOperation='source-over';
};
