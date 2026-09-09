/* Browser proof for the standalone visual master, not native watchOS proof.
   WATCH_MASTER_PLAYWRIGHT_MODULE names an installed Playwright module. */
const assert=require('node:assert/strict');
const path=require('node:path');
const fs=require('node:fs');
const {pathToFileURL}=require('node:url');
const {chromium}=require(process.env.WATCH_MASTER_PLAYWRIGHT_MODULE||'playwright');
const root=path.resolve(__dirname,'../..');
const out=path.join(root,'design/concepts/watch/previews');
fs.mkdirSync(out,{recursive:true});
(async()=>{
 const browser=await chromium.launch({channel:'chrome',headless:true});
 const page=await browser.newPage({viewport:{width:1440,height:1100}});
 const errors=[],requests=[];
 page.on('pageerror',e=>errors.push(e.message));
 page.on('request',r=>{if(/^https?:/.test(r.url()))requests.push(r.url())});
 await page.goto(pathToFileURL(path.join(root,'design/concepts/watch/watch-master.html')).href);
 await page.evaluate(()=>document.fonts.ready);
 assert.equal(await page.evaluate(()=>document.fonts.check('16px Game')),true);
 const screens=await page.evaluate(()=>WATCH_MASTER.screens);
 assert.equal(screens.length,14);
 let cases=0;
 for(const size of ['46','40']){
  await page.selectOption('#size',size);
  for(const state of ['loaded','offline','empty']){
   await page.selectOption('#state',state);
   for(const screen of screens){
    await page.evaluate(s=>WATCH_MASTER.select(s),screen);
    await page.locator('#watch .wbody').waitFor();
    assert(await page.locator('#watch').innerText());
    const invalid=await page.locator('#watch img').evaluateAll(is=>is.filter(i=>!i.complete||!i.naturalWidth).map(i=>i.src.slice(0,40)));
    assert.deepEqual(invalid,[],size+'/'+state+'/'+screen);
    const bounds=await page.locator('#watch').boundingBox();
    assert(bounds.width>200);
    cases++;
   }
  }
 }
 await page.selectOption('#state','loaded');
 await page.selectOption('#size','46');
 for(const route of ['inventory','quest','skills','home','history','equipment','settings']){
  await page.evaluate(()=>WATCH_MASTER.select('launcher'));
  await page.locator('#watch .hex[data-go="'+route+'"]').click();
  assert.equal(await page.evaluate(()=>selected),route);
 }
 await page.evaluate(()=>WATCH_MASTER.select('home'));
 const clearance=await page.evaluate(()=>{const body=document.querySelector('#watch .wbody').getBoundingClientRect(),island=document.querySelector('#watch .island').getBoundingClientRect();return body.bottom<=island.top+1});
 assert(clearance,'resource island overlaps the scrolling viewport');
 await page.locator('#watch .island [data-go="energy"]').click();
 assert.equal(await page.locator('#watch .wtitle').innerText(),'Energy');
 assert.match(await page.locator('#watch').innerText(),/88/);
 await page.locator('#watch [data-go="recovery"]').click();
 assert.match(await page.locator('#watch').innerText(),/61 → 88/);
 await page.evaluate(()=>WATCH_MASTER.select('home'));
 await page.locator('#watch .island [data-go="move"]').click();
 assert.match(await page.locator('#watch').innerText(),/12/);
 await page.evaluate(()=>WATCH_MASTER.select('skills'));
 assert.equal(await page.locator('#watch [data-skill]').count(),15);
 for(let i=0;i<15;i++){
  await page.evaluate(()=>WATCH_MASTER.select('skills'));
  await page.locator('#watch [data-skill="'+i+'"]').click();
  assert.equal(await page.locator('#watch .wtitle').innerText(),await page.evaluate(i=>names[i],i));
 }
 await page.evaluate(()=>{selectedSkill=0;WATCH_MASTER.select('skill')});
 assert.match(await page.locator('#watch').innerText(),/333 XP/);
 await page.locator('#watch [data-go="history"]').click();
 await page.locator('#watch [data-go="receipt"]').click();
 await page.locator('#watch [data-go="levelup"]').click();
 assert.match(await page.locator('#watch').innerText(),/is now 30/);
 assert(!/Next|Skip|Continue/.test(await page.locator('#watch').innerText()));
 await page.locator('#watch [data-back]').click();
 assert.equal(await page.locator('#watch .wtitle').innerText(),'XP receipt');
 for(let n=1;n<=11;n++){
  await page.evaluate(n=>{const s=WATCH_MASTER.screens.find(s=>WATCH_MASTER.meta[s].refs.includes(n));WATCH_MASTER.select(s)},n);
  await page.locator('[data-ref="'+n+'"]').click();
  await page.locator('#dialogImage').evaluate(i=>i.decode());
  await page.keyboard.press('Escape');
  assert.equal(await page.locator('#dialog').evaluate(e=>e.classList.contains('open')),false);
 }
 await page.evaluate(()=>WATCH_MASTER.select('home'));
 await page.locator('[data-capture]').click();
 await page.locator('#dialogImage').evaluate(i=>i.decode());
 await page.keyboard.press('Escape');
 await page.locator('.eyebrow').first().click();
 await page.screenshot({path:path.join(out,'watch-master-home.png'),fullPage:true});
 await page.evaluate(()=>WATCH_MASTER.setView('overview'));
 await page.locator('#overviewGrid img').evaluateAll(is=>Promise.all(is.map(i=>i.decode())));
 assert.equal(await page.locator('.overview-card').count(),14);
 await page.screenshot({path:path.join(out,'watch-master-overview.png'),fullPage:true});
 await page.locator('.overview-card[data-select="energy"]').click();
 assert.equal(await page.locator('#watch .wtitle').innerText(),'Energy');
 await page.selectOption('#size','40');
 await page.check('#large');
 await page.check('#motion');
 for(const screen of screens){
  await page.evaluate(s=>WATCH_MASTER.select(s),screen);
  assert((await page.locator('#watch .wbody').innerText()).length>0);
  cases++;
 }
 await page.evaluate(()=>WATCH_MASTER.select('home'));
 await page.screenshot({path:path.join(out,'watch-master-small-large-text.png'),fullPage:true});
 await page.uncheck('#large');
 await page.uncheck('#motion');
 await page.setViewportSize({width:390,height:844});
 await page.selectOption('#size','46');
 await page.evaluate(()=>WATCH_MASTER.select('home'));
 assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),'page overflows mobile viewport');
 await page.screenshot({path:path.join(out,'watch-master-mobile.png'),fullPage:true});
 assert.deepEqual(errors,[]);
 assert.deepEqual(requests,[]);
 const result={date:'2026-09-09',type:'HTML browser proof only',browser:await browser.version(),screens:screens.length,renderedStateCases:cases,referenceDialogs:11,skillRoutes:15,fontLoaded:true,externalRequests:0,pageErrors:0,checks:['40/46 mm','loaded/offline/first visit','large text','reduced motion','Energy/Move Points routes','receipt/celebration routes','reference and native comparison dialogs','overview navigation','mobile width','embedded image decode']};
 fs.writeFileSync(path.join(out,'browser-check.json'),JSON.stringify(result,null,2)+'\n');
 for(const p of fs.readdirSync(out).filter(p=>p.endsWith('.png'))){
  fs.writeFileSync(path.join(out,p.replace(/\.png$/,'.prompt.txt')),'prompt: Not image generated. Browser screenshot of watch-master.html from check_watch_master.cjs; HTML design evidence, not native watchOS proof.\n');
 }
 await browser.close();
 process.stdout.write(JSON.stringify(result)+'\n');
})().catch(e=>{console.error(e);process.exit(1)});
