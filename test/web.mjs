// Optional browser smoke test. Start dashboard.jl and install Playwright first.
import {chromium} from 'playwright';
import assert from 'node:assert/strict';
const browser = await chromium.launch({channel:process.env.BROWSER_CHANNEL||'msedge',headless:true});
try {
 const page=await browser.newPage({viewport:{width:1340,height:920}});
 let errors=[];
 page.on('pageerror',e=>errors.push(String(e)));
 page.setDefaultTimeout(60000);
 await page.goto('http://127.0.0.1:'+(process.env.FINANCE_PORT||8765)+'/');
 await page.locator('.plot svg').waitFor();
 for(const route of ['portfolio','market','risk','bond','backtest','options','reports']){
  await page.locator('nav [href="#'+route+'"]').click();
  await page.locator(route==='reports'?'.list .link':'.plot svg').first().waitFor();
  if(route==='options'){
   await page.selectOption('#name','calendar_spread');
   await page.fill('#vol','33');
   await page.fill('#bump','23');
   await page.click('button.primary');
   await page.getByRole('heading',{name:'Call calendar spread'}).waitFor();
   await page.getByRole('heading',{name:'Stress windows'}).waitFor();
   assert.equal(await page.locator('section').filter({hasText:'Stress windows'}).locator('tbody tr').count(),8);
   const link=await page.getByText('Custom factsheet').getAttribute('href');
   const pdfUrl=new URL(link,page.url());
   assert.equal(pdfUrl.searchParams.get('bump'),'23');
   const response=await page.request.get(pdfUrl.href);
   assert.equal(response.headers()['content-type'],'application/pdf');
   assert.equal((await response.body()).subarray(0,5).toString(),'%PDF-');
   await page.locator('[data-series="vega"]').click();
   assert.match(await page.locator('.legend').innerText(),/Vega/);
  }
  if(route==='risk'){
   const count=await page.locator('#case option').count();
   const rows=page.locator('tbody tr');
   assert.equal(await rows.count(),count);
   for(const row of await rows.all()){
    const [name,index,...values]=await row.locator('td').allTextContents();
    const total=parseFloat(values.pop());
    const contribution=values.reduce((sum,x)=>sum+parseFloat(x),0);
    assert(Math.abs(total-contribution)<0.04,name+' contributions do not reconcile');
   }
  }
  if(route==='bond'){
   await page.fill('#yield','4');
   await page.click('button.primary');
   await page.getByText('$100.00',{exact:true}).first().waitFor();
  }
  console.log(route,await page.locator('#title').innerText());
  if(process.env.FINANCE_PREVIEW)await page.screenshot({path:'tmp/pdfs/web-'+route+'.png'});
 }
 await page.locator('#compare').click();
 await page.locator('#comparison table').waitFor();
 await page.locator('[data-run]').first().click();
 await page.waitForFunction(()=>document.querySelector('#status').textContent.startsWith('Saved'));
 await page.setViewportSize({width:390,height:844});
 await page.locator('nav [href="#portfolio"]').click();
 await page.locator('.plot svg').waitFor();
 assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1));
 assert.deepEqual(errors,[]);
}finally{await browser.close();}
