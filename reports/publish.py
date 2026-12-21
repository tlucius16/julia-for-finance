"""Publish course notes, chapter results, exercises, solutions and portfolio reports."""
from pathlib import Path
from io import BytesIO
import re
import sys

from reportlab.lib.utils import simpleSplit
from press import Press, read, num, L, R, H, SUB, INK, TEAL, RULE, RUST, SERIF, SANS, BOLD, STAMP, publish
from strategy_pdf import factsheet

ROOT = Path(__file__).resolve().parents[1]
CONTENT = ROOT / "course"
CHARTS = {
    1:"Growth of one dollar in bond funds", 2:"One-day value at risk, fraction of NAV",
    3:"Daily portfolio volatility estimates", 4:"Frontier of annual returns and volatility",
    5:"Implied volatility by strike relative to spot",6:"Growth of one dollar in the out-of-sample rotation",
    7:"European option marks per unit of the underlying",8:"Treasury yields in percent",
    9:"Profit at expiry by terminal stock price",
    14:"One sequence of shocks and three index paths",15:"Put values and immediate exercise in USD",
    16:"SABR volatility smiles by correlation (%)",17:"Cumulative attribution, percentage points",
    18:"Value under parallel shifts in USD thousands",19:"Cumulative default probabilities by recovery (%)",
    20:"Trading profit before and after costs",21:"Trade distribution over the execution window",
    22:"Forecast errors by chronological fold, basis points",23:"Cash demands and distributions in millions",
    24:"Surplus under curve shifts in USD thousands",25:"Change in net asset value as shocks intensify (%)",
    26:"Portfolio weights as view uncertainty rises",27:"Probability of at least k defaults (%)",
    28:"Probability of stress and the following allocation",29:"Value of a dollar after the initial training window",
    30:"Simulated portfolio value after costs, USD millions"
}
SPECIAL = {10:"10-walk-forward",11:"11-fixed-income",12:"12-dynamic-hedging",13:"13-multi-asset"}
LINK = re.compile(r"\[([^]]+)\]\((https?://[^)]+)\)")


def sections(i):
    text=(CONTENT/f"{i:02}.md").read_text(encoding="utf-8")
    chunks=re.split(r"^## (.+)$",text,flags=re.M)
    out=dict(zip(chunks[1::2],map(str.strip,chunks[2::2])))
    out["title"]=chunks[0].strip().lstrip("# ")
    out["file"]=next((ROOT/"notebooks").glob(f"{i:02}_*.jl")).name
    for key in ("Practice","Solutions"):
        assert len(re.findall(r"^\d\. ",out[key],re.M))==3, (i,key)
    return out


def body(text):
    return LINK.sub(r"\1",text).replace(chr(96),"").replace("**","")


def pdf_path(root,i):
    return root / "pdf" / (SPECIAL.get(i, sections(i)["file"][:-3].replace("_","-"))+".pdf")


def lesson(i,root):
    d=sections(i)
    folder=root/"lessons"/f"{i:02}"
    meta=read(folder/"meta.csv")[0]
    raw=read(folder/"table.csv")
    series=read(folder/"curve.csv")
    doc=Press(d["title"])
    doc.start(f"Chapter {i:02}",d["title"],"Run summary",
              f'{meta["utc"][:16].replace("T"," ")} UTC    /    {d["file"]}')
    doc.fit(meta["source"],L,111,size=10,color=SUB)
    doc.text(L,149,CHARTS[i],16,SERIF)
    doc.chart(186,series,154)
    doc.text(L,402,"Results from this run",16,SERIF)
    doc.grid(426,[{k:num(v) for k,v in r.items()} for r in raw],154)
    doc.line(L,607,R,607,TEAL,1.3)
    doc.text(L,630,"HOW TO READ THE TABLE",9,BOLD,TEAL)
    limit=body(d["Limits"])
    for size in [10.5,10,9.5,9]:
        if len(simpleSplit(limit,SANS,size,R-L))*13<100:
            break
    doc.paragraph(652,limit,size,SUB,13)
    doc.end()
    doc.save(pdf_path(root,i))


def cover(doc,title,subtitle,lines):
    doc.box(0,0,612,792,INK)
    doc.box(45,53,23,12,"#A2E0BF")
    doc.text(78,64,"JULIA FOR FINANCE     /     COURSE EDITION",10,BOLD,"#DEECE7")
    doc.fit(title,45,175,520,44,SERIF,"#FFFFFF")
    doc.fit(subtitle,46,212,520,15,SANS,"#B9E1D2")
    for j in range(11):
        points=[(46,445-9*j),(180+j*7,445-9*j),(332+j*8,294+6*j),(566,294+6*j)]
        for (x,a),(z,b) in zip(points,points[1:]):
            doc.line(x,a,z,b,"#80CAAD" if j!=5 else "#F0B18A",1 if j!=5 else 3)
    doc.line(46,528,566,528,"#45615E")
    for j,line in enumerate(lines):
        doc.text(46,567+j*38,f"{j+1:02}",10,BOLD,"#91D4B9")
        doc.fit(line,85,567+j*38,475,12,SANS,"#F3F6F5")
    doc.text(46,738,STAMP,9,SANS,"#B6CCC5")
    doc.end()


def page_blocks(doc,blocks,top=114,bottom=727):
    def layout(size,draw=False):
        y=top
        for heading,value in blocks:
            if draw:
                doc.text(L,y+9,heading,15.5,SERIF,TEAL)
            y+=32
            for para in value.splitlines():
                if not para.strip():
                    continue
                numbered=bool(re.match(r"^\d\. ",para))
                x=L+25 if numbered else L
                if numbered and draw:
                    doc.text(L,y,para[:2],size,BOLD,RUST)
                plain=body(para[3:] if numbered else para)
                lines=simpleSplit(plain,SANS,size,R-x)
                for line in lines:
                    if draw:
                        doc.text(x,y,line,size,SANS,INK)
                    y+=size*1.35
                y+=size*.64
            y+=10
        return y-16
    for n in range(50,34,-1):
        if layout(n/4)<=bottom:
            layout(n/4,True)
            return
    raise ValueError(f"Text overflow on page {doc.c.getPageNumber()}")


def foundations(doc):
    doc.start("Course map","How to work through this book","Getting started")
    page_blocks(doc,[
        ("Follow one result from prices to a decision",
         "Start with the two-page explanation in each chapter. The next pages are run reports. Figures in worked examples are reference calculations and remain fixed as you change the inputs. Generated pages show the current run. Each chapter has three exercises. Write down a prediction before opening the separate solutions.\n"
         "For a first pass, run Chapters 01 through 04 and use Chapter 11 to connect statistical duration to a bond cash flow. For a derivatives course, read 05, 07, 09, 12 and 14 through 16. A portfolio team can start with 10 and 13 and then audit the final six chapters."),
        ("Run a calculation",
         "After installing the environment, use julia --project=. run.jl --quick --offline --all to build a synthetic edition. Run julia --project=. run.jl 14 for a single experiment. The files in notebooks are Julia scripts divided into cells with double hash marks. Start at the first cell to define variables before using them.\n"
         "A cached observation is a recorded market value. A fit estimates parameters from observations. A simulated path is generated by the model. A stress case asks what happens under specified conditions. Their interpretations differ even when their graphs look similar."),
        ("Audit the unit and the clock",
         "Record the as-of date, input currency, price convention and sampling interval. Check whether 0.02 means a two percent return or two hundredths of a percentage point. A basis point is 0.0001 in decimal units. Distinguish the signal date, execution date and settlement date. A small timing error can turn an untradeable rule into a persuasive backtest.")])
    doc.end()
    doc.start("Mathematical tools","From a price to a probability","Reference")
    page_blocks(doc,[
        ("Expectation and sampling error","A discrete expected payoff is the sum of each outcome times its probability. With equally likely gains of 12 and losses of 10, the mean is 1. Variance averages squared departures from that mean. Here it is 121, in squared currency units. Standard deviation returns to currency units.\nFor independent draws with finite variance, the standard error of the mean is about the sample standard deviation divided by the square root of the sample size. Multiplying the simulation count by four roughly halves that error. It cannot fix a misspecified distribution."),
        ("Matrices and constrained choices","Each row of X is one date. A vector w gives the fraction in each asset. Multiplying X by w gives portfolio returns for fixed beginning weights and simple returns. If S is the covariance matrix, portfolio variance is w' S w. An optimizer can minimize this quadratic subject to nonnegative weights and a total of one.\nFor two equally weighted assets with annual volatilities of 10% and 20% and zero correlation, variance is 0.25 times the sum of 0.01 and 0.04. The resulting volatility is about 11.18%. Positive correlation raises that value."),
        ("Numerical methods","Estimate a price slope by subtracting the price at x - h from the price at x + h and dividing by 2h. Repeat at half the step. A stable comparison is useful evidence of accuracy. Very small steps can amplify rounding errors.\nTo integrate a payoff against a density, multiply the two at ordered grid points and sum the trapezoid areas. Extend the integration range as well as refining the grid. A grid that misses extreme losses understates risk however finely it is divided.")])
    doc.end()


def build_books(root):
    from pypdf import PdfReader, PdfWriter
    pdf=root/"pdf"
    c=Press("Quantitative finance in Julia")
    questions=Press("Exercises")
    answers=Press("Worked solutions")
    edition="Synthetic edition" if "offline" in root.parts or "synthetic" in str(read(root/"lessons"/"01"/"meta.csv")[0]).lower() else "Market observations and seeded teaching models"
    cover(c,"Quantitative finance in Julia","From the first return to a portfolio decision",
          ["30 chapters with runnable Julia examples","90 exercises across three levels","Run reports alongside the mathematics",edition])
    cover(questions,"Practice notebook","90 problems across 30 chapters",
          ["Write your units and assumptions first.","Work by hand, then reproduce the calculation in Julia.","Compare with the solutions only after recording a prediction."])
    cover(answers,"Worked solutions","Checks for the 90 course problems",
          ["Follow the steps, including the signs and timing.","Recompute examples when market data or model inputs change.","Use the chapter scripts to test alternative assumptions."])
    descriptions=[sections(i) for i in range(1,31)]
    reports=[PdfReader(pdf_path(root,i)) for i in range(1,31)]
    c.start("Contents","The thirty chapters","Navigation")
    page=5
    page_map=[]
    for i,(d,report) in enumerate(zip(descriptions,reports),1):
        page_map.append(page)
        y=112+i*20.4
        if i%5==1:
            c.line(L,y-14,R,y-14,RULE)
        c.text(L,y,f"{i:02}",9,BOLD,TEAL)
        c.fit(d["title"],L+32,y,435,10.5)
        c.text(R,y,str(page),10,BOLD,SUB,"right")
        page+=2+len(report.pages)
    c.end()
    foundations(c)
    for i,d in enumerate(descriptions,1):
        label=f"Chapter {i:02}"
        footer=f"notebooks/{d['file']}   /   Run with julia --project=. run.jl {i}"
        c.start(label,d["title"],"Theory",footer)
        page_blocks(c,[("The question",d["Question"]),("Intuition",d["Intuition"]),("Mathematics",d["Mathematics"])])
        c.end()
        c.start(label,d["title"],"Application",footer)
        page_blocks(c,[("Worked example",d["Example"]),("Try it",d["Practice"]),("Limitations",d["Limits"]),("Further reading",d["Reading"])],bottom=687)
        for k,(name,url) in enumerate(LINK.findall(d["Reading"])[:3]):
            x=L+178*k
            c.fit("Read source "+str(k+1)+"   /   "+url.split("/")[2].removeprefix("www."),x,720,164,9,BOLD,TEAL)
            c.c.linkURL(url,(x,H-725,x+162,H-709),relative=0)
        c.end()
        questions.start(label,d["title"],"Practice",footer)
        page_blocks(questions,[("The question",d["Question"]),("Exercises",d["Practice"])],bottom=443)
        for y in range(473,732,26):
            questions.line(L,y,R,y,RULE)
        questions.end()
        answers.start(label,d["title"],"Solutions",footer)
        blocks=[]
        for j,(q,a) in enumerate(zip([x for x in d["Practice"].splitlines() if x.strip()],
                                     [x for x in d["Solutions"].splitlines() if x.strip()]),1):
            blocks.append((f"Problem {j}",q[3:]+"\n"+a[3:]))
        page_blocks(answers,blocks)
        answers.end()
    questions.save(pdf/"exercises.pdf")
    answers.save(pdf/"solutions.pdf")
    c.c.save()
    core=PdfReader(BytesIO(c.stream.getvalue()))
    book=PdfWriter()
    book.append(core,pages=(0,4),import_outline=False)
    collection=PdfWriter()
    for i,(d,result) in enumerate(zip(descriptions,reports)):
        title=f"{i+1:02}  "+d["title"]
        assert len(book.pages)+1==page_map[i]
        book.append(core,pages=(4+2*i,6+2*i),outline_item=title,import_outline=False)
        book.append(result,import_outline=False)
        collection.append(result,outline_item=title,import_outline=False)
    for f in sorted((pdf/"desk").glob("*.pdf")):
        collection.append(str(f),outline_item=f.stem.replace("-"," ").title(),import_outline=False)
    for writer,title,file in [(book,c.title,"quantitative-finance"),(collection,"Chapter reports and portfolio reviews","report-collection")]:
        # Replace local report page numbers with the book's continuous numbering.
        if writer is book:
            from pypdf.annotations import Link
            for index,number in enumerate(page_map,1):
                y=112+index*20.4
                writer.add_annotation(page_number=1,annotation=Link(
                    rect=(L,H-y-3,R,H-y+10),target_page_index=number-1))
        for number,page in enumerate(writer.pages,1):
            if writer is book and number<=4:
                continue
            overlay=Press("Folio")
            right_footer = next((tag for tag in ("EDUCATIONAL MODEL", "SYNTHETIC INPUTS ONLY")
                                 if tag+"    /    USD" in page.extract_text()), None)
            if right_footer:
                overlay.box(R-195,754,200,27,"#FFFFFF")
                overlay.text(R-38,767,right_footer+"   /   USD",8,BOLD,SUB,"right")
            else:
                overlay.box(R-46,754,51,27,"#FFFFFF")
            overlay.text(R,767,str(number),9,BOLD,TEAL,"right")
            overlay.end()
            overlay.c.save()
            page.merge_page(PdfReader(BytesIO(overlay.stream.getvalue())).pages[0])
        writer.add_metadata({"/Title":title,"/Author":"Julia for Finance"})
        out=BytesIO()
        writer.write(out)
        publish(out,pdf/f"{file}.pdf")


def atlas(root):
    combined=Press("Options strategy atlas")
    sources=sorted(f.parent for f in (root/"strategies").glob("*/summary.csv"))
    if not sources:
        raise ValueError("Run strategies.jl --all first")
    cover(combined,"Options strategy atlas",f"{len(sources)} structures at the first expiry",
          ["Read the opening trades and the payoff on the same page.","The simulated distribution uses a physical drift assumption.",
           "Replay reprices modeled options on underlying returns.","Capital proxies omit broker-specific margin and assignment."])
    for folder in sources:
        factsheet(combined,folder)
        single=Press(read(folder/"summary.csv")[0]["title"])
        factsheet(single,folder)
        single.save(root/"pdf"/"strategies"/(folder.name+".pdf"))
    combined.save(root/"pdf"/"options-atlas.pdf")


if __name__=="__main__":
    mode=sys.argv[1]
    output=Path(sys.argv[-1])
    if mode=="lesson":
        lesson(int(sys.argv[2]),output)
    elif mode in ("book","edition","atlas"):
        if mode=="edition":
            for i in range(1,31):
                if i not in SPECIAL:
                    lesson(i,output)
        if mode!="atlas":
            build_books(output)
        if (output/"strategies").is_dir():
            atlas(output)
    else:
        raise SystemExit("Usage: publish.py {lesson N|book|edition|atlas} output")
