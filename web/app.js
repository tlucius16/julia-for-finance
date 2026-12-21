'use strict';
const $=s=>document.querySelector(s), content=$('#content'), statusEl=$('#status');
const pages={
  portfolio:['Portfolio review','Portfolio','M3 20V5m0 15h18M7 16v-5m5 5V5m5 11V8'],
  market:['Market overview','Markets','M2 13h5l3-9 4 16 3-11 2 4h3'],
  risk:['Crisis simulator','Risk & stress','M12 2l8 4v6q0 6-8 10-8-4-8-10V6z M8 12l3 3 5-6'],
  options:['Options laboratory','Options','M2 18h6l8-12h6M2 6h5l10 12h5'],
  bond:['Fixed income','Fixed income','M3 20h18M6 17V9m6 8V9m6 8V9M2 6h20L12 2z'],
  backtest:['Walk-forward backtest','Backtesting','M2 18l6-8 4 3 8-9m-6 0h6v6M2 21h20'],
  reports:['Reports & saved runs','Reports','M5 2h10l4 4v16H5zM14 2v6h5M8 12h8M8 16h6']
};
const colors=['#007469','#b35b30','#5073a3','#896195','#785d16'];
const num=(v,d=2)=>typeof v==='number'?v.toLocaleString('en-US',{minimumFractionDigits:d,maximumFractionDigits:d}):String(v??'—');
const pct=v=>typeof v==='number'?num(v*100)+'%':'—';
const usd=x=>typeof x==='number'?(x<0?'−':'')+'$'+num(Math.abs(x)):x;
const escapeText=s=>String(s).replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;');
const cards=items=>`<div class="cards">${items.map(([k,v,n])=>`<div class="stat"><b>${k}</b><strong>${v}</strong><span>${n}</span></div>`).join('')}</div>`;
const grid=(cols,rows)=>`<div class="scroll"><table><thead><tr>${cols.map(k=>`<th>${k}</th>`).join('')}</tr></thead><tbody>${rows.map(r=>'<tr>'+r.map(v=>`<td>${escapeText(v)}</td>`).join('')+'</tr>').join('')}</tbody></table></div>`;
const panel=(title,inside,bar='')=>`<section><div class="row"><h2>${title}</h2>${bar}</div>${inside}</section>`;
const plot=`<div class="legend"></div><div class="plot"></div>`;
const tools=(items,key)=>`<div class="toolbar">${items.map(name=>`<button class="${key===name?'chosen':''}" data-series="${escapeText(name)}">${escapeText(name)}</button>`).join('')}</div>`;
const note=t=>`<div class="note">${t}</div>`;
const link=(url,txt)=>`<a class="link" href="${url}" target="_blank" rel="noopener">${txt} <span>PDF ↗</span></a>`;
const report=(file,txt)=>link('/api/pdf?file='+encodeURIComponent(file),escapeText(txt));
const fmtInput=(k,label,value,a,b,step=1)=>`<div><label for="${k}">${label}</label><input required id="${k}" name="${k}" type="number" min="${a}" max="${b}" step="${step}" value="${value}"></div>`;
const select=(key,label,items,selected)=>`<div class="choose"><label for="${key}">${label}</label><select id="${key}" name="${key}">${items.map(s=>{const [val,title]=Array.isArray(s)?s:[s,s];return `<option value="${escapeText(val)}" ${String(val)===String(selected)?'selected':''}>${escapeText(title)}</option>`}).join('')}</select></div>`;
let base,route,seq=0,chartState;
async function get(url){const r=await fetch(url); const j=await r.json();if(!r.ok)throw Error(j.error||r.statusText);return j;}
function draw({x,series},el=$('.plot')){
 if(!el||!x.length)return;
 chartState={x,series};
 el.previousElementSibling.innerHTML=series.map((s,i)=>`<span><i style="border-color:${colors[i]}"></i>${escapeText(s.name)}</span>`).join('');
 const w=el.clientWidth||640,h=w<480?210:260,pad=61,right=w-21,bottom=h-26;
 const vals=series.flatMap(s=>s.values).filter(Number.isFinite);
 const mx=Math.max(...vals),mn=Math.min(...vals),margin=(mx-mn)*.065||1,lo=mn-margin,hi=mx+margin;
 const dataX=Number.isFinite(Number(x[0]))?x.map(Number):x.map((v,i)=>i);
 const X=i=>pad+(right-pad)*(dataX[i]-dataX[0])/(dataX.at(-1)-dataX[0]||1);
 const Y=v=>10+(bottom-10)*(hi-v)/(hi-lo);
 let html=`<svg viewBox="0 0 ${w} ${h}" aria-label="${escapeText(series.map(s=>s.name).join(', '))}" role="img"><defs><linearGradient id="wash" x1="0" x2="0" y1="0" y2="1"><stop offset="0%" stop-color="#128772" stop-opacity=".20"/><stop offset="100%" stop-color="#128772" stop-opacity=".01"/></linearGradient></defs>`;
 for(let i=0;i<=4;i++){
   const v=lo+(hi-lo)*i/4;
   html+=`<path stroke="#dfe8e5" d="M${pad} ${Y(v)}H${right}"/><text x="${pad-8}" y="${Y(v)+4}" text-anchor="end" fill="#5f7372" font-size="11">${num(v,hi-lo<4?2:1)}</text>`;
 }
 if(lo<0&&hi>0)html+=`<path stroke="#819992" stroke-dasharray="4 4" d="M${pad} ${Y(0)}H${right}"/>`;
 const ticks=Math.min(6,Math.max(2,Math.floor(w/110)),x.length-1);
 for(let i=0;i<=ticks;i++){
   let j=Math.round((x.length-1)*i/ticks);
   let txt=String(x[j]).includes('-')&&String(x[j]).length>=10?String(x[j]).slice(0,7):num(Number(x[j]),1);
   html+=`<text x="${X(j)}" y="${h-5}" text-anchor="${i===ticks?'end':'middle'}" fill="#5f7372" font-size="11">${txt}</text>`;
 }
 series.forEach((s,i)=>{
   const points=s.values.map((v,j)=>[X(j).toFixed(1),Y(v).toFixed(1)].join(',')).join(' ');
   if(!i) html+=`<polygon points="${pad},${bottom} ${points} ${right},${bottom}" fill="url(#wash)"/>`;
   html+=`<polyline fill="none" stroke="${colors[i]}" stroke-width="${i===0?2:1.55}" points="${points}" stroke-linejoin="round"/>`;
 });
 el.innerHTML=html+`<path id="cursor" stroke="#506661" stroke-dasharray="3 3"/></svg><div hidden class="tip"></div>`;
 const tip=el.querySelector('.tip');
 el.onpointermove=e=>{
   const pos=e.clientX-el.getBoundingClientRect().left;
   let j=0;while(j<x.length-1&&pos>(X(j)+X(j+1))/2)j++;
   el.querySelector('#cursor').setAttribute('d',`M${X(j)} 8V${bottom}`);
   tip.innerHTML='<b>'+escapeText(Number.isFinite(Number(x[j]))?num(Number(x[j])):x[j])+'</b>'+series.map(s=>`<br>${escapeText(s.name)} &nbsp; ${num(s.values[j],3)}`).join('');
   tip.hidden=false; tip.style.top='10px';tip.style.left=Math.max(0,Math.min(w-tip.offsetWidth,pos>w*.6?pos-tip.offsetWidth-10:pos+10))+'px';
 };
 el.onpointerleave=()=>{tip.hidden=true;el.querySelector('#cursor').removeAttribute('d');};
}
let timer; window.addEventListener('resize',()=>{clearTimeout(timer);timer=setTimeout(()=>{if(chartState&&$('.plot'))draw(chartState);},120);});
function choices(dict,initial){
 document.querySelectorAll('[data-series]').forEach(btn=>btn.onclick=()=>{
  document.querySelectorAll('[data-series]').forEach(b=>b.classList.toggle('chosen',btn===b));
  draw(dict[btn.dataset.series]);
 });
 draw(dict[initial]);
}
function overview(){
 const p=base.performance.find(r=>r.strategy==='Risk + puts');
 const u=base.performance.find(r=>r.strategy==='Risk limit'), c=base.charts;
 const coverage=base.put_cover==null?'':"Target coverage is "+pct(base.put_cover)+" of US equities. ";
 content.innerHTML=cards([['Ending wealth',usd(p.end_millions)+'M','From '+usd(base.initial_millions)+'M invested'],['Annual growth',pct(p.cagr),'Compounded after costs'],['Worst drawdown',pct(p.drawdown),pct(u.drawdown)+' without puts'],['Daily ES · 95%',pct(p.es95),'Average tail loss']])+
 panel('Portfolio value',plot+note('USD millions after costs. Drawdown shows the hedged portfolio in percent. Hover over the chart for daily values.'),tools(['Wealth','Drawdown'],'Wealth'))+
 '<div class="split">'+panel('Allocation at last close',grid(['Holding','Target','Core','USD M'],base.holdings.map(h=>[h.Asset,h.Policy,h.Final_core,num(h.Value_USDm)])))+
 panel('Strategy comparison',base.performance.map(p=>`<div class="bar">${p.strategy} <span>${usd(p.end_millions)}M</span><div><i style="width:${100*p.end_millions/Math.max(...base.performance.map(x=>x.end_millions))}%"></i></div></div>`).join('')+`<p>${coverage}Put prices are modeled from index closes.</p>${report('13-multi-asset.pdf','Committee review')}`)+'</div>';
 choices({Wealth:c.wealth,Drawdown:c.drawdown},'Wealth');
}
function markets(){
 const c=base.charts;
 content.innerHTML=cards([['S&P 500',num(base.spx),base.spx_date],['VIX3M',num(base.vix),base.spx_date],['10Y Treasury',num(base.rate)+'%',base.rate_date],['SPY index',num(c.market.series[0].values.at(-1)),base.market_date]])+
 panel('Market history',plot+note('SPY is rebased to 100 using adjusted closes. Rates are annual percentages. VIX3M is quoted in volatility points.'),tools(['SPY','Yields','VIX3M'],'SPY'))+
 panel('Portfolio metrics',grid(['Rule','Annual growth','Volatility','Worst drawdown','ES 95%'],base.performance.map(p=>[p.strategy,pct(p.cagr),pct(p.annual_vol),pct(p.drawdown),pct(p.es95)])));
 choices({SPY:c.market,Yields:c.rates,VIX3M:c.vix},'SPY');
}
function fields(){
 const input=fmtInput;
 if(route==='options')return select('name','Strategy',base.catalog.map(c=>[c.strategy,c.title]),'iron_condor')+input('spot','Spot · $',100,5,5000,.01)+input('strike','Strike %',100,60,140)+input('vol','Volatility %',20,5,150)+input('days','Expiry days',45,7,365)+input('wing','Wing %',5,1,20)+input('bump','IV shock (pts)',15,0,75)+input('capital','Capital · $',100000,100,1e8);
 if(route==='backtest')return select('rule','Allocation rule',['Momentum','Risk parity','Min variance'])+select('frequency','Rebalance',['monthly','quarterly','yearly'])+input('lookback','Training days',252,150,756)+input('cost','Cost · bp',3,0,100,.5);
 if(route==='bond')return input('years','Years left',5,1,30)+input('coupon','Coupon %',4,0,25,.1)+input('yield','Annual yield %',5,-2,25,.1);
 return select('case','Stress direction',base.stress_names.map((x,i)=>[i+1,x]),7)+input('equity','Equities %',55,0,90)+input('bonds','Govt bonds %',25,0,90)+input('credit','Credit %',15,0,90)+input('duration','Duration',6,1,20,.5)+input('loss','Loss limit %',25,1,95);
}
function result(r,q){
 const area=$('#result'); if(!area)return;
 if(route==='options'){
   const s=r.summary,series={'P&L':r.chart,...r.greeks};
   area.innerHTML=cards([['Entry cost',usd(s.entry_cost),'Negative means credit'],['Maximum loss',usd(s.max_loss),'One package'],['Profit odds',pct(s.pop),num(s.simulations,0)+' physical paths'],['Simulated mean',usd(s.mean_pnl),'Net of modeled fills']])+
    panel(s.title,`<p>${s.description}</p>`+plot+note(s.axis+' · USD per package. Vega per volatility point, theta per day. Modeled European options.'),tools(Object.keys(series),'P&L'))+
    panel('Opening trades',grid(['Asset','Type','Units','Strike','Days','Price','Cost'],r.legs.map(l=>[l.asset,l.kind,l.quantity,num(l.strike),l.days_to_expiry,usd(l.price),usd(l.cost)]))+
    `<p>Break-even levels: ${s.break_evens}. The capital proxy permits ${s.packages} packages. The replay uses ${s.history_count} windows with ${pct(s.history_pop)} profitable. ${s.history_source}.</p>`,link('/api/factsheet?'+q,'Custom factsheet'))+
    panel('Stress windows',grid(['Event','Equity move','Rate shift','Current P&L','Expiry P&L'],(r.stresses||[]).map(t=>[t.event,pct(t.move),t.rate_bp+' bp',usd(t.immediate),usd(t.expiry)]))+
    note('Apply each index shock to the underlying, with modeled rate and volatility changes. Dispersion moves both assets together. The shocks are illustrative and do not follow actual option paths.'));
   choices(series,'P&L');return;
 }
 if(route==='risk'){
   const worst=r.results.reduce((a,b)=>a.total<b.total?a:b);
   area.innerHTML=cards([['Largest loss',pct(-worst.total),worst.name],['Reverse stress',r.threshold==null?'Outside grid':num(r.threshold)+'×','First loss-limit crossing'],['Bills',pct(r.weights[3]),'Residual allocation'],['Cases',r.results.length,'Conditional shocks']])+
    panel('What breaches the loss limit?',plot+note('Horizontal axis scales every shock in the selected case. Vertical axis is the change in NAV (%). The search stops at five times the scenario.'))+
    panel('Historical windows',grid(['Case','Index move','Equities','Rates','Credit','Liquidity','Operations','Total'],r.results.map(s=>[s.name,pct(s.index),pct(s.equity),pct(s.rates),pct(s.credit),pct(s.liquidity),pct(s.operations),pct(s.total)]))+`<p>${r.results.every(s=>s.source==='SPX closes')?'Index changes use S&P 500 closes.':'Some or all index changes are synthetic.'} Equities shows the weighted impact of the index move. The five contributions sum to Total before rounding. Dates and shocks appear in the crisis CSV.</p>`);
 }else if(route==='bond'){
   let b=r.risk;
   area.innerHTML=cards([['Dirty price',usd(b.dirty),'Per $100 face'],['Modified duration',num(b.modified),'Annual yield sensitivity'],['DV01',usd(b.dv01*10000),'Per $1M face'],['Convexity',num(b.convexity),'Years squared']])+
   panel('Price under a yield shock',plot+note('Parallel change in yield, in basis points. The cash flows are paid semiannually with no default or embedded options.'))+panel('Payment schedule',grid(['Years','Cash per $100','Present value'],r.flows.map(f=>[f.year,usd(f.amount),num(f.pv,4)])));
 }else{
   let b=r.metrics;
   area.innerHTML=cards([['Annual growth',pct(b.cagr),pct(r.comparison.cagr)+' equal weight'],['Volatility',pct(b.volatility),'Annualized'],['Worst drawdown',pct(b.max_drawdown),'From prior peak'],['Turnover',pct(b.annual_turnover),'One way per year']])+
    panel('Growth of one dollar',plot+note('Targets use prior closes. Trading occurs at the next close. Momentum omits the last 21 training sessions. Window changes alter the first investment date.'))+
    panel('Positions and contribution',grid(['ETF','Closing weight','Cumulative P&L per $1 before costs'],r.weights.map(w=>[w.ticker,pct(w.weight),num(w.profit,4)])));
 }
 draw(r.chart);
}
async function calculate(saved=null){
 const form=$('form');const n=++seq;
 if(saved)for(const [k,v] of Object.entries(saved.header.inputs))if(form.elements[k])form.elements[k].value=v;
 const q=new URLSearchParams(new FormData(form));
 statusEl.textContent='Calculating locally in Julia…';form.querySelector('button').disabled=true;
 try{
  const {result:r}=saved||await get('/api/'+route+'?'+q);
  if(n!==seq)return;
  statusEl.textContent=saved?'Saved calculation from '+saved.header.utc.slice(0,19)+' UTC. Apply to recalculate.':'';
  result(r,q);
  if(String(q)!==String(new URLSearchParams(new FormData(form))))statusEl.textContent='Inputs changed. Apply to refresh the results.';
 }catch(e){if(n===seq){statusEl.textContent=e.message;$('#result').innerHTML='';}}
 finally{form.querySelector('button').disabled=false;}
}
async function library(){
 const data=await get('/api/library');
 if(route!=='reports')return;
 const candidates=data.history.filter(h=>h.path==='/api/options');
 const list=candidates.map(h=>[h.id,(h.inputs.name??base.catalog[0].strategy).replaceAll('_',' ')+' / '+h.utc.slice(0,19).replace('T',' ')]);
 const compare=candidates.length<2?'':panel('Compare saved strategies', '<div class="controls">'+select('left','First run',list,list[0][0])+select('right','Second run',list,list[1][0])+'<button class="primary" id="compare">Compare</button></div><div id="comparison"></div>');
 const files=data.files, names={'09-portfolio-insurance.pdf':'09 · Portfolio insurance','10-walk-forward.pdf':'10 · Walk-forward portfolios','11-fixed-income.pdf':'11 · Fixed income','12-dynamic-hedging.pdf':'12 · Dynamic hedging','13-multi-asset.pdf':'13 · Multi-asset review'};
 const title=f=>names[f]||f.split('/').at(-1).replace('.pdf','').replaceAll(/[-_]/g,' ').replace(/\b[a-z]/g,m=>m.toUpperCase());
 const group=(heading,set)=>set.length?panel(heading,'<div class="list">'+set.map(f=>report(f,title(f))).join('')+'</div>'):'';
 content.innerHTML=group('Course publications',files.filter(f=>!f.includes('/')&&!/^[0-9]/.test(f)))+group('Portfolio reporting',files.filter(f=>f.startsWith('desk/')))+
 compare+panel('Recent calculations',note('Restore the inputs and results captured by a dashboard calculation. These stay on this computer.')+'<div class="list">'+data.history.slice(0,12).map(s=>`<button class="link" data-run="${s.id}">${pages[s.path.slice(5)][0]}<span>${s.utc.slice(0,19).replace('T',' ')} UTC</span></button>`).join('')+'</div>')+
 group('Chapter reports',files.filter(f=>/^[0-9]/.test(f)).sort())+
 group('Strategy factsheets',files.filter(f=>f.startsWith('strategies/')));
 if($('#compare'))$('#compare').onclick=async()=>{
   const choices=await Promise.all(['left','right'].map(k=>get('/api/saved?id='+$('#'+k).value)));
   const summary=choices.map(v=>v.result.summary);
   if(!$('#comparison'))return;
   const fields=[['Spot','spot',usd],['Strike','strike',usd],['Days','days_to_expiry',v=>v],['Volatility','volatility',pct],['Entry cost','entry_cost',usd],['Maximum loss','max_loss',usd],['Profit odds','pop',pct],['Mean profit','mean_pnl',usd],['Tail loss','es95',usd]];
   $('#comparison').innerHTML=grid(['Per package',...summary.map(s=>s.title)],fields.map(([label,key,fmt])=>[label,...summary.map(s=>fmt(s[key]))]));
 };
 document.querySelectorAll('[data-run]').forEach(btn=>btn.onclick=async()=>{
  try{const record=await get('/api/saved?id='+btn.dataset.run);history.pushState(null,'','#'+record.header.path.slice(5));render(record);}catch(e){statusEl.textContent=e.message;}
 });
}
function render(saved){
 seq++;route=Object.hasOwn(pages,location.hash.slice(1))?location.hash.slice(1):'portfolio';
 document.querySelectorAll('nav a').forEach(a=>a.classList.toggle('on',a.hash==='#'+route));
 $('#crumb').textContent='Workspace   /   '+pages[route][1];$('#title').textContent=pages[route][0];
 $('#asof').textContent=base.offline?'Synthetic data only':route==='portfolio'?base.dates.join('  –  '):'Local analysis';
 statusEl.textContent='';chartState=null;content.innerHTML='';window.scrollTo(0,0);
 if(route==='portfolio')return overview();
 if(route==='market')return markets();
 if(route==='reports')return library().catch(e=>statusEl.textContent=e.message);
 content.innerHTML=`<form class="controls">${fields()}<button class="primary">Apply</button></form><div id="result"></div>`;
 $('form').onsubmit=e=>{e.preventDefault();calculate();};
 $('form').oninput=()=>{statusEl.textContent='Inputs changed. Apply to refresh the results.';};
 calculate(saved);
}
$('#nav').innerHTML='<p>Workspace</p>'+Object.entries(pages).map(([k,[,label,icon]])=>`<a href="#${k}"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><path d="${icon}"/></svg>${label}</a>`).join('');
get('/api/base').then(data=>{base=data;$('#sample').textContent=data.offline?'Synthetic data only':'Cached market data';render();window.onhashchange=()=>render();}).catch(e=>{statusEl.textContent='Could not load inputs. Run the chapters first. '+e.message;});
