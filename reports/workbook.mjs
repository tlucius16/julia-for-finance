import { Workbook, SpreadsheetFile, FileBlob } from "@oai/artifact-tool";
import { readFile, writeFile, readdir, mkdir } from "node:fs/promises";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import assert from "node:assert/strict";

const env = process.env;
const root = fileURLToPath(new URL("../", import.meta.url));
const data = env.FINANCE_DATA_DIR || join(root, "data");
const trades = join(env.FINANCE_OUTPUT_DIR || join(root, "output"), "strategies");
const destination = resolve(env.FINANCE_WORKBOOK_DIR || join(root, "outputs", "finance-course"));
const file = join(destination, "finance-course.xlsx");
const preview = env.FINANCE_WORKBOOK_PREVIEWS;

async function rows(name, dir = data) {
  const path = join(dir, name + ".csv");
  const book = await Workbook.fromCSV(await readFile(path, "utf8"), {sheetName: "Data"});
  const [header, ...records] = book.worksheets.getItemAt(0).getUsedRange().values;
  assert(records.length, "Empty input " + path);
  return records.filter(r => r[0]).map(row =>
    Object.fromEntries(header.map((key, j) => [key, row[j]])));
}
function num(x) {
  assert(x !== null && x !== "" && Number.isFinite(Number(x)), "Invalid number " + x);
  return Number(x);
}
const money = x => x === "Inf" ? "Unbounded" : num(x);
const perf = await rows("13_performance");
const attribution = await rows("13_attribution");
const stresses = await rows("13_stresses");
const ledger = await rows("13_daily_ledger");
const curve = await rows("11_curve");
const cash = await rows("11_cash_flows");
const strategies = [];
for (const dir of await readdir(trades, {withFileTypes: true})) {
  if (!dir.isDirectory()) continue;
  const result = await rows("summary", join(trades, dir.name));
  assert(result.length === 1 && result[0].strategy === dir.name, "Invalid summary for " + dir.name);
  strategies.push(result[0]);
}
strategies.sort((a, b) => a.title.localeCompare(b.title, "en"));
assert(strategies.length > 0, "Run strategies.jl before generating the workbook.");
assert.deepEqual(perf.map(row => row.strategy), ["60/40", "Policy", "Risk limit", "Risk + puts"]);
assert.equal(stresses.length, 4);
assert.equal(attribution.length, 12);
assert.equal(curve.length, 20);
assert.equal(cash.length, 10);
const lastClose = ledger.filter((r, i) => r.date.slice(0,4) !== ledger[i+1]?.date.slice(0,4));

const font = "Helvetica Neue";
const wb = Workbook.create({defaultFont: font});
const ink = "#19384C", muted = "#48616D", teal = "#007F80", blue = "#174AB7";
const pale = "#E1EFF1", rule = "#BDD6D9", amber = "#FFF0BA";
const pct = '0.0%;(0.0%);0.0%';
const rate = '0.000%;(0.000%);0.000%';
const usd = '"$"#,##0.00;("$"#,##0.00);"-"';
const diff = '#,##0.00;(#,##0.00);0.00';
const count = '#,##0;(#,##0);"-"';
const decimal = '0.000000;(0.000000);0.000000';
const sheets = ["Portfolio", "Attribution", "Bond curve", "Strategies"];
const [portfolio, bridge, bonds, options] = sheets.map(name => wb.worksheets.add(name));
const ranges = new Map();
const bad = {fill:"#FDE3DD", font:{bold:true, color:"#9C2E25"}};
const col = idx => String.fromCharCode(65 + idx);
const get = (s, a) => s.getRange(a);
const value = (s, a, v) => { get(s,a).values = [[v]]; };
const block = (s, r, data, start=1) => {
  s.getRangeByIndexes(r-1, start, data.length, data[0].length).values = data;
};
function format(s, address, pattern) {
  const cells = get(s,address);
  cells.setNumberFormat(pattern);
  cells.format.horizontalAlignment = "right";
  if (pattern.includes("%")) cells.format.font.italic = true;
}
function formula(s, a, expr) {
  const cell = get(s,a);
  cell.formulas = [["="+expr]];
  cell.format.font.color = expr.includes("!") ? "#007342" : "#000000";
}
function userInput(s, address, initial, pattern, low, high) {
  value(s,address,initial);
  const cell = get(s,address);
  format(s,address,pattern);
  cell.format.fill = amber;
  cell.format.font.color = blue;
  cell.format.font.bold = true;
  cell.dataValidation = {rule:{type:"decimal", operator:"between", formula1:low, formula2:high}};
  cell.conditionalFormats.addCustom("=OR(COUNT("+address+")=0,"+address+"<"+low+","+address+">"+high+")", bad);
}
function init(s, title, widths, n) {
  const end = col(widths.length);
  s.showGridLines = false;
  s.tabColor = s === portfolio ? ink : teal;
  const range = "A1:"+end+n;
  ranges.set(s.name, range);
  const base = get(s,range);
  base.format.font = {name:font, size:10, color:ink};
  base.format.verticalAlignment = "center";
  base.format.rowHeight = 16;
  get(s,"A1").format.columnWidth = 2;
  widths.forEach((w,i) => { s.getCell(0,i+1).format.columnWidthPx = w; });
  value(s,"B2",env.FINANCE_SAMPLE === "synthetic" ? "Synthetic exercise  /  "+title : title);
  get(s,"B2").format.font = {name:font, bold:true, color:ink, size:14};
  get(s,"B2").format.rowHeight = 24;
  get(s,"B2:"+end+"2").format.borders = {bottom:{style:"thin", color:rule}};
  value(s,"B3",s.name);
  get(s,"B3").format.font.color = teal;
  get(s,"B4").format.rowHeight = 7;
}
function band(s,r,last,label) {
  value(s,"A"+r,"x");
  get(s,"A"+r).format.font.color = "#C0D0D6";
  const cells = get(s,"B"+r+":"+last+r);
  cells.format.fill = pale;
  cells.format.font.bold = true;
  cells.format.rowHeight = 19;
  cells.format.borders = {preset:"outside",style:"thin",color:rule};
  value(s,"B"+r,label);
  get(s,"B"+(r+1)).format.rowHeight = 6;
}
function header(s,r,labels,height=28) {
  block(s,r,[labels]);
  const area = s.getRangeByIndexes(r-1,1,1,labels.length);
  area.format.fill = "#F2F2F2";
  area.format.font.bold = true;
  area.format.horizontalAlignment = "center";
  area.format.wrapText = true;
  area.format.rowHeight = height;
}
function note(s,address,text) {
  value(s,address,text);
  const cell = get(s,address);
  cell.format.font.color = muted;
  cell.format.font.italic = true;
}
function total(s,address) {
  const cells = get(s,address);
  cells.format.font.bold = true;
  cells.format.borders = {top:{style:"thin",color:rule}};
}
function discrepancy(s,address,tolerance=0.01) {
  format(s,address,diff);
  const first = address.split(":")[0];
  get(s,address).format.font.color = ink;
  get(s,address).conditionalFormats.addCustom('=IF(COUNT('+first+')=0,TRUE,ABS('+first+')>'+tolerance+')',bad);
}
function lineChart(s, title, r1, r2, series, from, to, fmt) {
  const chart = s.charts.add("line", {});
  const ref = c => "'"+s.name+"'!$"+c+"$"+r1+":$"+c+"$"+r2;
  for (const [column,label,color] of series) {
    const item = chart.series.add(label);
    item.categoryFormula = ref("B");
    item.formula = ref(column);
    item.line = {fill:color,style:"solid",width:2.5};
  }
  chart.setPosition(from,to);
  chart.title = title;
  chart.apply({titleTextStyle:{typeface:font,fontSize:12}});
  chart.legend = {position:"top",textStyle:{typeface:font,fontSize:11}};
  chart.xAxis = {axisType:"textAxis",textStyle:{typeface:font,fontSize:10},
                 majorGridlines:null,minorGridlines:null};
  chart.yAxis = {numberFormatCode:fmt,numberFormatSourceLinked:false,
    textStyle:{typeface:font,fontSize:10},majorGridlines:{fill:"#F2F2F2",width:1}};
}

const finalYear = 24+lastClose.length;
const review = perf[0].drawdown_review;
init(portfolio,"Portfolio performance and stress tests at the final close",
  [186,126,128,119,126,130,117,120], Math.max(39,finalYear+4));
band(portfolio,5,"I","Portfolio comparison from "+ledger[0].date+" to "+ledger.at(-1).date);
header(portfolio,7,["Mandate","Ending NAV ($M)","Annual growth","Annual volatility","Max drawdown",
  "Daily ES 95%","Tracking error",review == null ? "Days beyond limit" :
    "Days below peak by >"+Number((100*num(review)).toFixed(4))+"%"],34);
block(portfolio,8,perf.map(r => [r.strategy,...["end_millions","cagr","annual_vol","drawdown",
  "es95","tracking_error","days_beyond_limit"].map(k => num(r[k]))]));
format(portfolio,"C8:C11",usd);
format(portfolio,"D8:H11",pct);
format(portfolio,"I8:I11",count);
note(portfolio,"B12","13_performance.csv reports positive values for drawdown and average loss on the worst 5% of days. Tracking error is relative to 60/40.");
band(portfolio,14,"I","Stress tests on the final portfolio with puts");
header(portfolio,16,["Scenario","Core ($M)","Option ($M)","Net ($M)","Net / NAV",
  "Julia total ($M)","Julia return","Gap ($)"]);
for (const [i,r] of stresses.entries()) {
  const n = i+17;
  block(portfolio,n,[[r.scenario,num(r.core_change)/1e6,num(r.option_change)/1e6]]);
  formula(portfolio,"E"+n,'IF(COUNT(C'+n+':D'+n+')=2,SUM(C'+n+':D'+n+'),"n.a.")');
  formula(portfolio,"F"+n,'IF(AND(COUNT(E'+n+')=1,$C$11>0),E'+n+'/$C$11,"n.a.")');
  block(portfolio,n,[[num(r.total)/1e6,num(r.pct_of_nav)/100]],6);
  formula(portfolio,"I"+n,'IF(COUNT(E'+n+',G'+n+')=2,ROUND((E'+n+'-G'+n+')*1000000,2),"n.a.")');
}
format(portfolio,"C17:E20",usd);
format(portfolio,"F17:F20",pct);
format(portfolio,"G17:G20",usd);
format(portfolio,"H17:H20",pct);
discrepancy(portfolio,"I17:I20");
note(portfolio,"B21","The dollar gap compares the recalculated net change with the total from 13_stresses.csv.");
band(portfolio,23,"I","Last available close of each year ($M)");
header(portfolio,25,["Close","Risk limit","Risk + puts"],20);
block(portfolio,26,lastClose.map(r => [r.date.slice(0,7),num(r.managed)/1e6,num(r.hedged)/1e6]));
format(portfolio,"C26:D"+(finalYear+1),usd);
note(portfolio,"B"+(finalYear+2),"13_daily_ledger.csv supplies the closing balances.");
lineChart(portfolio,"Portfolio value ($M)",26,finalYear+1,
  [["C","Risk limit",ink],["D","Risk + puts",teal]],"F25","I38",'0');

init(bridge,"What contributed to the portfolio with puts?",[255,158,158,162],34);
band(bridge,5,"E","Opening balance from the first ledger close");
header(bridge,7,["First close","Ending NAV ($M)","Day one P&L ($M)","Opening NAV ($M)"]);
const opening = ledger[0];
const firstProfit = num(opening.core_pnl)+num(opening.put_pnl)-num(opening.option_slippage);
block(bridge,8,[[new Date(opening.date+"T00:00:00Z"),num(opening.hedged)/1e6,firstProfit/1e6]]);
format(bridge,"B8","mmm d, yyyy");
formula(bridge,"E8",'IF(COUNT(C8:D8)=2,C8-D8,"n.a.")');
format(bridge,"C8:E8",usd);
note(bridge,"B9","The first row of 13_daily_ledger.csv includes the initial ETF trading costs.");
band(bridge,11,"E","Contributions to net profit from 13_attribution.csv");
header(bridge,13,["Source","Profit or loss ($M)","Share of net P&L","Cumulative NAV ($M)"]);
block(bridge,14,attribution.map(r => [r.source,num(r.dollars)/1e6]));
for (let n=14;n<=25;n++) {
  formula(bridge,"D"+n,'IF(AND(COUNT($C$26)=1,$C$26<>0),C'+n+'/$C$26,"n.a.")');
  const prev = n === 14 ? "E8" : "E"+(n-1);
  formula(bridge,"E"+n,'IF(COUNT('+prev+',C'+n+')=2,'+prev+'+C'+n+',"n.a.")');
}
value(bridge,"B26","Total net P&L");
formula(bridge,"C26",'IF(COUNT(C14:C25)=ROWS(C14:C25),SUM(C14:C25),"n.a.")');
formula(bridge,"D26",'IF(COUNT(D14:D25)=ROWS(D14:D25),SUM(D14:D25),"n.a.")');
format(bridge,"C14:C26",usd);
format(bridge,"D14:D26",pct);
format(bridge,"E14:E25",usd);
total(bridge,"B26:E26");
band(bridge,28,"E","Reconciliation to reported ending NAV");
block(bridge,30,[["Rebuilt NAV ($M)"],["Reported NAV ($M)"],["Difference ($)"]]);
formula(bridge,"C30","E25");
formula(bridge,"C31","Portfolio!C11");
formula(bridge,"C32",'IF(AND(COUNT(C30:C31)=2,Portfolio!C11>0),ROUND((C30-C31)*1000000,2),"n.a.")');
format(bridge,"C30:C31",usd);
discrepancy(bridge,"C32");
total(bridge,"B32:E32");
note(bridge,"B33","The difference is in dollars. A gap above one cent in absolute value needs review.");

init(bonds,"Treasury curve and bond repricing",[168,115,117,126,123,138,154],48);
band(bonds,5,"H","Semiannual curve from the two- and ten-year Treasury observations");
header(bonds,7,["Years","Par yield","Spot yield","6-month forward","Discount factor",
  "Rebuilt factor","Gap ($ per $1M)"]);
block(bonds,8,curve.map(r => [num(r.years),num(r.par_pct)/100,num(r.spot_pct)/100,
  num(r.forward_pct)/100,num(r.discount)]));
for (let n=8;n<=27;n++) {
  formula(bonds,"G"+n,'IF(AND(COUNT(B'+n+',D'+n+')=2,B'+n+'>0,D'+n+'>-2),(1+D'+n+'/2)^(-2*B'+n+'),"n.a.")');
  formula(bonds,"H"+n,'IF(COUNT(F'+n+':G'+n+')=2,ROUND((G'+n+'-F'+n+')*1000000,2),"n.a.")');
}
format(bonds,"B8:B27",'0.0');
format(bonds,"C8:E27",rate);
format(bonds,"F8:G27",decimal);
discrepancy(bonds,"H8:H27");
note(bonds,"B28","The gap compares the rebuilt factor with the discount factor from 11_curve.csv on $1M face value.");
band(bonds,30,"H","Five-year note with a 4% coupon per $100 face value");
value(bonds,"B32","Spot shift (bp)");
userInput(bonds,"C32",100,'#,##0;(#,##0);0',-10000,10000);
note(bonds,"E32","Shift all spot rates by the same number of basis points.");
header(bonds,33,["Years","Cash flow","Spot yield","Shifted yield","Base PV","Shifted PV","Price change"]);
block(bonds,34,cash.map(r => [num(r.years),num(r.cash)]));
for (let i=0;i<cash.length;i++) {
  const n=i+34, k=i+8;
  assert.equal(num(curve[i].years),num(cash[i].years));
  formula(bonds,"D"+n,'IF(AND(B'+n+'=B'+k+',COUNT(D'+k+')=1),D'+k+',"n.a.")');
  formula(bonds,"E"+n,'IF(AND(COUNT(D'+n+',$C$32)=2,ABS($C$32)<=10000),D'+n+'+$C$32/10000,"n.a.")');
  formula(bonds,"F"+n,'IF(AND(COUNT(C'+n+',G'+k+')=2,B'+n+'=B'+k+'),C'+n+'*G'+k+',"n.a.")');
  formula(bonds,"G"+n,'IF(AND(COUNT(C'+n+',E'+n+')=2,E'+n+'>-2),C'+n+'/(1+E'+n+'/2)^(2*B'+n+'),"n.a.")');
  formula(bonds,"H"+n,'IF(COUNT(F'+n+':G'+n+')=2,G'+n+'-F'+n+',"n.a.")');
}
value(bonds,"B44","Total");
for (const c of ["C","F","G","H"]) {
  const range = c+"34:"+c+"43";
  formula(bonds,c+"44",'IF(COUNT('+range+')=ROWS('+range+'),SUM('+range+'),"n.a.")');
  format(bonds,c+"34:"+c+"44",usd);
}
format(bonds,"B34:B43","0.0");
format(bonds,"D34:E43",rate);
total(bonds,"B44:H44");
note(bonds,"B45","Base PV discounts the payments from 11_cash_flows.csv at spot rates. The chapter also prices this note at a flat yield.");
note(bonds,"B46","Set the shift to zero to check that the two present values agree.");
bonds.freezePanes.freezeRows(7);

const last = 9+strategies.length;
init(options,"Option trades at first expiry",[201,112,56,102,110,97,106,101,96,99,115,121,89],last+6);
value(options,"B5","Sizing budget ($)");
userInput(options,"C5",num(strategies[0].capital),usd,0,1e9);
note(options,"E5","The budget changes package counts only. Each package includes opening costs in P&L and loss estimates.");
band(options,7,"N","Physical simulations and price replay with modeled premiums");
header(options,9,["Strategy","Asset","Days","Credit ($)","Max loss ($)","Simulated win rate","Mean P&L ($)",
  "ES 95% ($)","Replay type","Replay win rate","Replay P&L ($)","Reserve ($)","Packages"],38);
block(options,10,strategies.map(r => [r.title,r.second_underlying ? r.underlying+"/"+r.second_underlying : r.underlying,
  num(r.days_to_expiry),num(r.premium),money(r.max_loss),num(r.pop),num(r.mean_pnl),num(r.es95),
  r.history_source.startsWith("Synthetic") ? "Synthetic" : "Historical",num(r.history_pop),num(r.history_mean_pnl),
  money(r.capital_required)]));
for (let n=10;n<=last;n++) {
  formula(options,"N"+n,'IF(OR(COUNT($C$5)=0,$C$5<0,$C$5>1000000000),"n.a.",IF(M'+n+
    '="Unbounded",0,IF(AND(COUNT(M'+n+')=1,M'+n+'>0),INT($C$5/M'+n+'),"n.a.")))');
}
for (const c of ["E","F","H","I","L","M"]) format(options,c+"10:"+c+last,usd);
for (const c of ["G","K"]) format(options,c+"10:"+c+last,pct);
format(options,"D10:D"+last,count);
get(options,"J10:J"+last).format.horizontalAlignment = "center";
format(options,"N10:N"+last,"#,##0");
get(options,"N10:N"+last).conditionalFormats.addCustom('=N10="n.a."',bad);
options.freezePanes.freezeRows(9);
options.freezePanes.freezeColumns(2);
note(options,"B"+(last+2),"Each strategy’s summary.csv gives the net option premium before costs. A negative credit means a debit.");
note(options,"B"+(last+3),"ES 95% is the mean loss in the worst 5% of simulated outcomes. The replay column reports average P&L across price windows.");
note(options,"B"+(last+4),"Unbounded losses have no fully funded size. A synthetic replay substitutes seeded prices when the local cache has no full window.");
note(options,"B"+(last+5),"Each trade uses its own saved assumptions. Rerun all strategies together for a common comparison.");

// Exercise input changes on a reopened copy so the export retains the run values.
wb.worksheets.setActiveWorksheet("Portfolio");
wb.recalculate();
await mkdir(destination,{recursive:true});
await (await SpreadsheetFile.exportXlsx(wb)).save(file);
const saved = await SpreadsheetFile.importXlsx(await FileBlob.load(file));
const sheet = name => saved.worksheets.getItem(name);
const cell = (s,a) => get(sheet(s),a).values[0][0];
const near = (s,a,expected,tol=1e-7) => {
  const actual = cell(s,a);
  assert(typeof actual === "number" && Math.abs(actual-expected)<tol,
    s+"!"+a+" returned "+actual+", expected "+expected);
};
const errors = /#REF!|#DIV\/0!|#VALUE!|#NAME\?|#N\/A|#NUM!|#NULL!|#SPILL!|#CALC!/;
for (const [index,name] of sheets.entries()) {
  const tab = saved.worksheets.getItemAt(index);
  assert.equal(tab.name,name);
  assert.equal(cell(name,"B3"),name);
  const source = wb.worksheets.getItem(name);
  const range = ranges.get(name);
  assert.deepEqual(get(tab,range).formulas,get(source,range).formulas);
  for (const row of get(tab,range).values) {
    for (const x of row) if (typeof x==="string") assert(!errors.test(x),name+" has error "+x);
  }
  if (preview) {
    await mkdir(preview,{recursive:true});
    const img = await saved.render({sheetName:name,range,scale:1,format:"png"});
    await writeFile(join(preview,name+".png"),new Uint8Array(await img.arrayBuffer()));
  }
}
const scan = await saved.inspect({kind:"match",searchTerm:errors.source,options:{useRegex:true,maxResults:5}});
assert(!errors.test(scan.ndjson),scan.ndjson);
if (preview) console.log((await saved.inspect({kind:"table",range:"Portfolio!B16:I20",
  include:"values,formulas",tableMaxRows:5,tableMaxCols:8})).ndjson);
near("Portfolio","C11",num(ledger.at(-1).hedged)/1e6);
near("Attribution","C32",0,0.01);
near("Attribution","C30",num(perf[3].end_millions));
for (const [i,r] of stresses.entries()) {
  near("Portfolio","F"+(17+i),num(r.pct_of_nav)/100);
  near("Portfolio","I"+(17+i),0,0.01);
}
for (let n=8;n<=27;n++) near("Bond curve","H"+n,0,0.01);
const expectedPV = cash.reduce((total,r,i) => total + num(r.cash)*num(curve[i].discount),0);
near("Bond curve","F44",expectedPV);
for (const [i,r] of strategies.entries()) {
  const reserve = money(r.capital_required);
  const packages = reserve === "Unbounded" ? 0 : Math.floor(num(strategies[0].capital)/reserve);
  near("Strategies","N"+(i+10),packages);
}
function change(s,a,v) {
  value(sheet(s),a,v);
  saved.recalculate();
}
change("Bond curve","C32",0);
near("Bond curve","H44",0);
change("Bond curve","C32",null);
assert.equal(cell("Bond curve","H44"),"n.a.");
change("Strategies","C5",0);
near("Strategies","N10",0);
change("Strategies","C5",null);
assert.equal(cell("Strategies","N10"),"n.a.");
change("Attribution","C14",null);
assert.equal(cell("Attribution","C32"),"n.a.");
console.log("Verified "+sheets.length+" tabs and "+strategies.length+" strategy summaries in "+file);
