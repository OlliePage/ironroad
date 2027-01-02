// Working hands and relaxed hands are different drawings. The palm,
// handle and curled fingertips are separate in depth. Both sides of the
// grasp share one centreline, even for a longer tool tilted up at the wrist.
const {ImageData, Path2D, loadImage} = require('@napi-rs/canvas');
const {painting} = require('./armour.cjs');
const rig = require('./rig-config.json');

const materials = {
  bare: 'bare', leather_palm_guards: 'leather', abbey_handwraps: 'abbey',
  knurled_gauntlets: 'ironbound', plate_gauntlets: 'plate', blackiron_gauntlets: 'blackiron',
};
for (const item of ['stoker_gauntlets','twinbell_bracers','still_hour_handwraps',
  'fellrunners_gloves','tidewalker_gloves','linen_wrist_wraps']) materials[item]=item;
const masters = 'design/style/portrait-poses/grips/';

// The key points are measured on the 1254 px leather sitting. Follow the
// thumb along the top of the wood and the four pads around the underside.
// No wood from the sitting can survive outside this contour.
const palm = new Path2D(`M460 0H1040L918 711Q880 759 828 790L758 1005
  Q541 1061 323 820L260 650L320 582Q255 474 331 393L390 301Z`);
const fingers = new Path2D(`M314 589Q403 697 464 585Q503 558 541 601
  Q555 616 544 655Q605 619 637 680Q650 704 638 726Q682 698 719 750
  Q735 772 718 822Q747 789 771 833Q795 883 750 932
  L716 1002L686 1060L530 1064L263 833L261 672Z`);
const thumb = new Path2D(`M334 405Q302 445 293 480Q284 507 314 549
  L349 604Q375 653 420 612Q460 581 450 532
  Q438 452 406 410Q367 386 334 405Z`);

// Align the end of the forearm with the fixed wrist. Changing the angle of
// a long pole rotates the grasp around that joint. Blend *only* skin proximal
// to the cuff. Never squash or rotate the handle separately from the palm.
function turn(g, grip, angle, drawing) {
  // The distal hand follows the shaft. On the inside of the wrist the
  // rotation tapers back to the forearm. This leaves the four finger
  // contacts rigid and prevents a kink in the wrist on very steep poles.
  if (angle === 42) return g;
  const final = drawing(), [x0,y0] = grip;
  const rgba = g.getImageData(0,630,350,350), data=rgba.data;
  const bent = final.createImageData(350,350);
  const [ax,ay]=rig.one.handles['42'];
  for (let j=0;j<350;j++) for (let x=1;x<345;x++) {
    const y=j+630;
    const normal=(x-(x0+ax)/2)*.834-(y-(y0+ay)/2)*.552;
    const u=Math.max(0,Math.min(1,(normal-26)/66));
    const t=1-u*u*(3-2*u), theta=t*(angle-42)*Math.PI/180;
    const dx=x-ax-t*(x0-ax),dy=y-ay-t*(y0-ay);
    const a=ax+dx*Math.cos(theta)+dy*Math.sin(theta);
    const b=ay-dx*Math.sin(theta)+dy*Math.cos(theta)-630;
    if (a<0||a>=349||b<0||b>=349) continue;
    const i=(Math.floor(b)*350+Math.floor(a))*4;
    const r=a%1,s=b%1;
    for(let k=0;k<4;k++) {
      const p=i+k;
      bent.data[(j*350+x)*4+k]=(data[p]*(1-r)+data[p+4]*r)*(1-s)
        +(data[p+1400]*(1-r)+data[p+1404]*r)*s;
    }
  }
  final.putImageData(bent,0,630);
  return final;
}

function wrist(g, drawing) {
  const result = drawing();
  result.drawImage(g.canvas,0,0);
  result.clearRect(0,0,1024,751);
  const rgba = g.getImageData(0,675,340,80).data;
  for (let y=701; y<751; y++) {
    let start=340, end=0;
    for (let x=74;x<340;x++) {
      if (rgba[((y-675)*340+x)*4+3]<120) continue;
      start=Math.min(start,x);
      end=Math.max(end,x+1);
    }
    if (end<=start) continue;
    const u=Math.min(1,Math.max(0,(y-721)/30));
    const t=u*u*(3-2*u);
    const dx=191+(start-191)*t, w=48+(end-start-48)*t;
    result.globalAlpha=Math.min(1,(y-701)/20);
    result.drawImage(g.canvas,start-1,y,end-start+2,1,dx-1,y,w+2,1);
  }
  return result;
}

// Project the brushwork once, straight into the export. The back of
// the hand fades into the wrist below its fixed elbow.
async function handles({drawing,paint}) {
  const book = {};
  for (const [name,material] of Object.entries(materials)) {
    const hand = await loadImage(masters+material+'.png');
    const cuts = {};
    for (const [angle,grip] of Object.entries(rig.one.handles)) {
      const key = 'pose/hold-'+material+'-'+angle;
      const [x,y] = rig.one.handles['42'];
      // Measured shaft centres in each sitting at x=550, before the
      // common projection. The thicker gloves have a lower palm.
      const [centre, tilt] = ({still_hour_handwraps:[720.2,41.91],
        stoker_gauntlets:[706.4,42.47],tidewalker_gloves:[730,43.21]})[material] || [701,42];
      function project(path, front) {
        const g = drawing();
        g.save();
        g.translate(x,y);

        g.scale(.185,.185);
        g.translate(-570,-719);
        const cut = new Path2D(path);
        if (front) cut.addPath(thumb);
        g.clip(cut);
        g.translate(550,701);
        g.rotate((42-tilt)*Math.PI/180);
        g.translate(-550,-centre);
        g.drawImage(hand,0,0,1254,1254);
        g.restore();
        const curled = turn(g,grip,Number(angle),drawing);
        return front ? curled : wrist(curled,drawing);
      }
      cuts[angle] = {palm:paint(key,project(palm,false),1),
        fingers:paint(key+'-curl',project(fingers,true),1)};
    }
    book[name] = cuts;
  }
  return book;
}

// The opposite hand and both hands on a bar use the registered sitting
// of the matching suit, including the articulated metal over each knuckle.
async function gauntlets({pose,drawing,paint}) {
  const result = {};
  for (const id of ['knurled_gauntlets','plate_gauntlets','blackiron_gauntlets']) {
    const art = await painting(pose,materials[id]);
    const key = 'kit/'+pose+'-'+id;
    function cut(mask) {
      const g = drawing();
      const skin = art.pixels.map((c,i) => mask[i] ? c : 0);
      g.putImageData(new ImageData(new Uint8ClampedArray(skin.buffer),1024,1536),0,0);
      return g;
    }
    const g = drawing();
    g.fill(new Path2D('M138 729H281V900H138Z M710 729H873V900H710Z'));
    result[id] = {layer:paint(key,cut(art.hands),.75),
      over:paint(key+'-fingers',cut(art.fingers),.75),
      erase:pose === 'one' ? paint(key+'-cut',g) : undefined};
  }
  return result;
}

module.exports = {handles,gauntlets};
