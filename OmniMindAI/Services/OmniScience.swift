import Foundation

enum OmniScience {
    static func requested(_ text:String) -> Bool {
        text.range(of:#"(?i)\b(?:график\w*|диаграмм\w*|построй крив\w*|визуализ\w*|симуляци\w*|смоделируй|plots?|chart|simulate|simulation)\b"#,options:.regularExpression) != nil
    }
    static func localPlot(_ query:String,files:[ChatAttachment]) -> String? {
        let q = query.lowercased().trimmingCharacters(in:.whitespacesAndNewlines.union(.punctuationCharacters))
        if files.isEmpty && q == "пример графика" { return "```plot\n"+sample+"\n```" }
        guard ["построй график","покажи график","график","plot","построй график по данным"].contains(q),files.count == 1,let file=files.first else { return nil }
        let ext=(file.fileName as NSString).pathExtension.lowercased()
        guard ["csv","tsv","json"].contains(ext),let data=file.binaryBytes ?? file.textContent.map({ Data($0.utf8) }), data.count<=512000 else { return nil }
        var x="x", y="y", points=[[Double]]()
        if ext=="json" {
            guard let pairs=try? JSONDecoder().decode([[Double]].self,from:data),
                  pairs.allSatisfy({ $0.count==2 && $0.allSatisfy(\.isFinite) }) else { return nil }
            points=pairs
        } else {
            guard let raw=String(data:data,encoding:.utf8) else { return nil }
            let lines=raw.split(whereSeparator:\.isNewline)
            guard let first=lines.first,lines.count<=2001 else { return nil }
            let separator:Character=first.contains("\t") ? "\t" : first.contains(";") ? ";" : ","
            for (i,row) in lines.enumerated() {
                let cells=row.split(separator:separator,omittingEmptySubsequences:false).map { $0.trimmingCharacters(in:.whitespaces) }
                guard cells.count==2 else { return nil }
                let values=cells.compactMap { Double($0.replacingOccurrences(of:",",with:".")) }
                if i==0 && values.isEmpty && cells.allSatisfy({ !$0.isEmpty && $0.count<64 }) { x=cells[0];y=cells[1];continue }
                guard values.count==2,values.allSatisfy(\.isFinite) else { return nil }
                points.append(values)
            }
        }
        guard !points.isEmpty,points.count<=2000 else { return nil }
        let series:[String:Any]=["name":y,"points":points,"dots":true]
        let payload:[String:Any]=["title":file.fileName,"x":x,"y":y,"series":[series]]
        guard let bytes=try? JSONSerialization.data(withJSONObject:payload) else { return nil }
        return "```plot\n"+String(decoding:bytes,as:UTF8.self)+"\n```"
    }
    static let prompt = #"""
    В чате есть интерактивный график. При просьбе построить его верни короткий вывод и блок Markdown из трёх обратных кавычек с языком plot, внутри только JSON, затем закрой блок. Пример
    ```plot
    {"title":"Колебания","x":"Время, с","y":"Амплитуда","domain":[0,10],"params":{"k":[1,0.1,5,0.1]},"series":[{"name":"Сигнал","expr":"sin(k*x)"},{"name":"Данные","points":[[1,0.84],[2,0.91]],"dots":true}]}
    ```
    Независимая переменная всегда x, операции + - * / ^, числа, pi, e, функции sqrt exp log log10 sin cos tan abs sinh cosh tanh asin acos atan. Умножение только явное *. Параметр=[значение,минимум,максимум,шаг]. До 6 линий, до 6 параметров. Для данных используй настоящие точки без выдумок, не смешивай пример с данными человека. Для логарифмических осей logX или logY true. Не отправляй в /image. Если только спрашивают про возможности, ответь словами. Для сложных численных расчётов, 3D или анимации создай автономный HTML с Canvas или WebGL блоком html path=index.html, без внешних библиотек. Укажи физические допущения.
    """#
    static let sample = #"""
    {"title":"Тёмная энергия · w(a)","x":"Масштабный фактор a","y":"w","domain":[0,5],"params":{"eps":[-0.2,-1,1,0.01],"p":[2,0.1,5,0.1],"q":[1,0.1,4,0.1]},"series":[{"name":"ΛCDM","expr":"-1"},{"name":"Модель","expr":"-1+eps*x^p*exp(-q*x)"}]}
    """#
    static func page(_ json:String) -> String {
        template.replacingOccurrences(of:"__PAYLOAD__",with:Data(json.utf8).base64EncodedString())
    }
    // Only the app-supplied renderer runs inline. Expressions never enter a JS evaluator.
    static let template = ##"""
<!doctype html><html lang="ru"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data: blob:">
<style>
*{box-sizing:border-box}body{margin:0;padding:12px;background:#10131a;color:#ecf3ff;font:14px -apple-system,system-ui}h3{margin:0 0 6px;font-size:17px}#chart{touch-action:none;width:100%;height:230px;display:block}button{color:#65dcff;background:#1f2936;border:0;border-radius:10px;padding:8px 13px;font-size:15px}header,.row,.keys{display:flex;align-items:center;gap:7px;flex-wrap:wrap}header{justify-content:space-between}label{display:grid;grid-template-columns:68px 1fr 76px;align-items:center;margin:8px 0;gap:6px}input{min-width:0;width:100%;accent-color:#58d4ff;background:#202733;color:white;border:0;border-radius:7px;padding:6px}#value{font:12px ui-monospace,monospace;color:#d0dbe9;min-height:22px;padding-top:5px}.keys{font-size:12px}#err{color:#ffb482;white-space:pre-wrap}small{color:#97a9c5}
</style>
<header><h3 id="title"></h3><div class="row"><button id="minus">−</button><button id="plus">+</button><button id="home">Сброс</button></div></header>
<div id="keys" class="keys"></div><svg id="chart" xmlns="http://www.w3.org/2000/svg"></svg><div id="value"></div><div id="controls"></div><div id="err"></div>
<script>
'use strict'
const $=id=>document.getElementById(id), svg=$('chart'), colors=['#4edbff','#ffbf65','#bc94ff','#6be0a4','#ff829b','#cdda80']
const error=msg=>{throw Error(msg)}, finite=Number.isFinite, fmt=x=>Number(x.toPrecision(5)).toString()
let spec={};try{spec=JSON.parse(new TextDecoder().decode(Uint8Array.from(atob('__PAYLOAD__'),c=>c.charCodeAt(0))))}catch{}
const params=Object.create(null), fns='sqrt exp log log10 sin cos tan abs sinh cosh tanh asin acos atan'.split(' ')
function compile(raw){
 const s=String(raw).replace(/−/g,'-').replace(/\*\*/g,'^')
 if(s.length>600)error('Слишком длинная формула')
 const t=s.match(/(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?|[A-Za-z_]\w*|[^\s]/g)||[]
 if(t.length>200)error('Слишком много операций')
 let i=0
 function expr(min=0){
  let a=t[i++],fn
  if(a==='('){fn=expr();if(t[i++]!==')')error('Нужна скобка )')}
  else if(a==='-'||a==='+'){let inner=expr(3);fn=x=>a==='-'?-inner(x):inner(x)}
  else if(finite(Number(a)))fn=()=>Number(a)
  else if(a==='x')fn=x=>x
  else if(a==='pi'||a==='e')fn=()=>a==='pi'?Math.PI:Math.E
  else if(Object.hasOwn(params,a))fn=()=>params[a]
  else if(fns.includes(a)&&t[i++]==='('){let z=expr();if(t[i++]!==')')error('Нужна скобка )');fn=x=>Math[a](z(x))}
  else error('Неизвестный элемент формулы '+(a||''))
  while(i<t.length){
   const op=t[i],p=({'+':1,'-':1,'*':2,'/':2,'^':4})[op]
   if(!Number.isInteger(p)||p<min)break
   i++;const l=fn,r=expr(p+(op==='^'?0:1))
   fn=x=>op==='+'?l(x)+r(x):op==='-'?l(x)-r(x):op==='*'?l(x)*r(x):op==='/'?l(x)/r(x):l(x)**r(x)
  }
  return fn
 }
 const out=expr();if(i!==t.length)error('Проверь знак умножения и скобки');return out
}
const X=x=>spec.logX?Math.log10(x):x,Y=y=>spec.logY?Math.log10(y):y,inv=x=>spec.logX?10**x:x
let series=[],lo,hi,initial,rows=[],w,h,dx,hover=null
function label(parent,tag,text){let n=document.createElement(tag);parent.append(n);n.textContent=text;return n}
function el(tag,attrs,text){
 const n=document.createElementNS(svg.namespaceURI,tag)
 for(let k in attrs)n.setAttribute(k,attrs[k])
 if(text!=null)n.textContent=text
 svg.append(n);return n
}
function draw(){
 $('err').textContent='';svg.replaceChildren();rows=[]
 w=Math.max(270,svg.clientWidth);h=svg.clientHeight;dx=w-78
 svg.setAttribute('viewBox','0 0 '+w+' '+h);svg.setAttribute('width',w);svg.setAttribute('height',h)
 el('rect',{width:w,height:h,fill:'#10131a'})
 let low=Infinity,high=-Infinity
 const curves=series.map((s,k)=>{
  const pairs=s.fn?Array.from({length:501},(_,i)=>{let x=inv(lo+(hi-lo)*i/500);return [x,s.fn(x)]}):s.points
  return pairs.map(([x,y])=>{
   const a=X(x),b=Y(y)
   if(!finite(a)||!finite(b)||a<lo-1e-10||a>hi+1e-10)return null
   low=Math.min(low,b);high=Math.max(high,b);rows.push([k+1,x,y]);return [a,b,x,y]
  })
 })
 if(!rows.length){$('err').textContent='В этом диапазоне нет определённых точек. Измени границы или проверь логарифмические оси.';return}
 const pad=(high-low||Math.abs(high)||1)*.08
 low-=pad;high+=pad
 const px=x=>62+(x-lo)*dx/(hi-lo),py=y=>h-40-(y-low)*(h-66)/(high-low)
 function txt(x,y,text,anchor='middle'){el('text',{x,y,fill:'#aebcd1','font-family':'system-ui','font-size':11,'text-anchor':anchor},text)}
 txt(4,13,(spec.y||'y')+(spec.logY?' · log':''),'start');txt(w/2,h-3,(spec.x||'x')+(spec.logX?' · log':''))
 for(let i=0;i<=4;i++){
  const a=lo+(hi-lo)*i/4,b=low+(high-low)*i/4
  el('path',{d:'M'+px(a)+' 25V'+(h-39)+' M62 '+py(b)+'H'+(w-16),stroke:'#2d3848'})
  txt(px(a),h-22,fmt(inv(a)),i===4?'end':'middle');txt(56,py(b)+3,fmt(spec.logY?10**b:b),'end')
 }
 let info=[]
 curves.forEach((curve,k)=>{
  const s=series[k];let path='',last=null,nearest=null
  for(const pt of curve){
   if(!pt){last=null;continue}
   const x=px(pt[0]),y=py(pt[1])
   if(!s.dots)path+=(last===null||(s.fn&&Math.abs(last-y)>.7*h)?'M':'L')+x+' '+y
   if((s.dots||curve.length===1)&&curve.length<=2000)el('circle',{cx:x,cy:y,r:2.6,fill:colors[k]})
   if(hover!=null&&(!nearest||Math.abs(x-hover)<Math.abs(px(nearest[0])-hover)))nearest=pt
   last=y
  }
  if(path)el('path',{d:path,stroke:colors[k],'stroke-width':2,fill:'none'})
  if(nearest){el('circle',{cx:px(nearest[0]),cy:py(nearest[1]),r:4,fill:colors[k]});info.push(s.name+' ('+fmt(nearest[2])+', '+fmt(nearest[3])+')')}
 })
 $('value').textContent=info.join(' · ')||'Коснись линии для значений · веди для сдвига'
}
function init(){
 $('title').textContent=spec.title||'График'
 const entries=Object.entries(spec.params||{})
 if(entries.length>6||!Array.isArray(spec.series)||spec.series.length<1||spec.series.length>6)error('Нужны 1–6 рядов и до 6 параметров')
 for(let [key,[v,min,max,step]] of entries){
  if(!/^[a-zA-Z_]\w{0,14}$/.test(key)||['x','pi','e',...fns].includes(key)||![v,min,max,step].every(finite)||step<=0||min>=max||v<min||v>max)error('Проверь параметр '+key)
  params[key]=v;let line=label($('controls'),'label',key)
  const inputs=['range','number'].map(type=>{let u=label(line,'input','');Object.assign(u,{type,min,max,step,value:v});return u})
  for(const u of inputs)u.oninput=()=>{let a=u.valueAsNumber;if(finite(a)&&min<=a&&a<=max){params[key]=a;for(let b of inputs)if(b!==u)b.value=a;draw()}}
 }
 let a=Infinity,b=-Infinity
 series=spec.series.map((s,i)=>{
  let name=String(s.name||s.expr||'Ряд '+(i+1)).slice(0,80)
  label($('keys'),'span','● '+name).style.color=colors[i]
  if(s.expr)return {name,fn:compile(s.expr)}
  if(!Array.isArray(s.points)||s.points.length>2000)error('Нужно до 2000 пар чисел в ряду')
  for(const pt of s.points){
   if(!Array.isArray(pt)||pt.length!==2||!pt.every(finite))error('Нужны пары [x,y]')
   if(finite(X(pt[0]))){a=Math.min(a,pt[0]);b=Math.max(b,pt[0])}
  }
  return {name,points:s.points,dots:s.dots}
 })
 const bounds=spec.domain||(a<b?[a,b]:(finite(a)?(spec.logX?[a/2,a*2]:[a-1,a+1]):[-5,5]))
 if(!Array.isArray(bounds)||bounds.length!==2||!bounds.every(finite))error('Проверь диапазон')
 initial=bounds.map(X);[lo,hi]=initial
 if(!finite(hi-lo)||hi<=lo)error('Неверные границы оси X')
 function zoom(f){let mid=(lo+hi)/2,r=(hi-lo)*f/2;if(r>1e-13&&finite(r)){lo=mid-r;hi=mid+r;hover=null;draw()}}
 $('plus').onclick=()=>zoom(.6);$('minus').onclick=()=>zoom(1.6);$('home').onclick=()=>{[lo,hi]=initial;hover=null;draw()}
 let prev=null
 svg.onpointerdown=e=>{svg.setPointerCapture(e.pointerId);prev=e.clientX;hover=e.clientX-svg.getBoundingClientRect().left;draw()}
 svg.onpointermove=e=>{if(prev===null)return;let d=(prev-e.clientX)*(hi-lo)/dx;prev=e.clientX;lo+=d;hi+=d;hover=e.clientX-svg.getBoundingClientRect().left;draw()}
 svg.onpointerup=svg.onpointercancel=()=>{prev=null}
 window.onresize=draw;draw()
}
window.getChart=kind=>{
 if(!rows.length)return ''
 if(kind==='csv')return 'series,x,y\n'+rows.map(r=>r.join(',')).join('\n')
 const out=svg.cloneNode(true)
 out.setAttribute('style','width:'+w+'px;height:'+h+'px')
 return new XMLSerializer().serializeToString(out)
}
try{init()}catch(e){$('err').textContent=e.message}
</script></html>
"""##
}

