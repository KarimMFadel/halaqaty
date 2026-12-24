"use strict";
// Draws the footer logo once with a pen when it comes into view, then puts the
// normal picture back. The drawing is copied from the approved sample,
// docs/engineering/design/logo-motion-final.html. Without this script, or when
// the device asks for less motion, the finished logo is shown.
{
const PARTS=[
["M50 5 C44 17 17 19 18 42 C20 37 24 36 25 36 C26 25 43 24 50 14 C57 24 74 25 75 36 C76 36 80 37 82 42 C83 19 56 17 50 5 Z","M82 42 C83 19 56 17 50 5 C44 17 17 19 18 42","M75 36 C74 25 57 24 50 14 C43 24 26 25 25 36"],
["M39 23 C37 36 14 35 11 51 C10 57 10 62 12 66 C14 52 28 49 36 42 C41 38 44 30 44 23 Z","M39 23 C37 36 14 35 11 51 C10 57 10 62 12 66","M44 23 C44 30 41 38 36 42 C28 49 14 52 12 66"],
["M61 23 C63 36 86 35 89 51 C90 57 90 62 88 66 C86 52 72 49 64 42 C59 38 56 30 56 23 Z","M61 23 C63 36 86 35 89 51 C90 57 90 62 88 66","M56 23 C56 30 59 38 64 42 C72 49 86 52 88 66"],
["M30 46 C29 57 9 61 9 77 L9 90 L15 86 L15 77 C15 65 35 60 36 46 Z","M30 46 C29 57 9 61 9 77 L9 90","M36 46 C35 60 15 65 15 77 L15 86"],
["M70 46 C71 57 91 61 91 77 L91 90 L85 86 L85 77 C85 65 65 60 64 46 Z","M70 46 C71 57 91 61 91 77 L91 90","M64 46 C65 60 85 65 85 77 L85 86"],
["M22 69 C19 73 18 77 18 82 L18 87 L23 90 Z","M22 69 C19 73 18 77 18 82 L18 87","M22 69 L23 90"],
["M78 69 C81 73 82 77 82 82 L82 87 L77 90 Z","M78 69 C81 73 82 77 82 82 L82 87","M78 69 L77 90"],
["M28 79 C31 76 36 75 40 75 L40 79 C36 79 32 80 30 82 Z","M40 75 C36 75 31 76 28 79","M40 79 C36 79 32 80 30 82"],
["M43 74 C48 73 52 73 57 74 L57 78 C52 77 48 77 43 78 Z","M57 74 C52 73 48 73 43 74","M57 78 C52 77 48 77 43 78"],
["M60 75 C64 75 69 76 72 79 L70 82 C68 80 64 79 60 79 Z","M72 79 C69 76 64 75 60 75","M70 82 C68 80 64 79 60 79"],
["M25 81 C25 87 29 89 36 91 L36 86 C30 85 27 83 25 81 Z","M25 81 C25 87 29 89 36 91","M25 81 C27 83 30 85 36 86"],
["M39 87 C46 89 54 89 61 87 L61 93 C54 95 46 95 39 93 Z","M39 93 C46 95 54 95 61 93","M39 87 C46 89 54 89 61 87"],
["M64 86 C70 85 73 83 75 81 C75 87 71 89 64 91 Z","M64 91 C71 89 75 87 75 81","M64 86 C70 85 73 83 75 81"]];
const STARS=[["M50 18 L53 22 L50 26 L47 22 Z",50,22],["M85 88 L88 91 L85 94 L82 91 Z",85,91],["M15 88 L18 91 L15 94 L12 91 Z",15,91]];
function sample(d,n){const e=document.createElementNS("http://www.w3.org/2000/svg","path");e.setAttribute("d",d);const L=e.getTotalLength();return Array.from({length:n+1},(_,i)=>{const p=e.getPointAtLength(L*i/n);return[p.x,p.y]})}
const parts=PARTS.map(([d,a,b])=>{
  const A=sample(a,40),B=sample(b,40),m=A.map((p,i)=>[(p[0]+B[i][0])/2,(p[1]+B[i][1])/2]);
  const width=Math.max(...A.map((p,i)=>Math.hypot(p[0]-B[i][0],p[1]-B[i][1])))*1.35;
  const out=(p,q,k)=>{const l=Math.hypot(p[0]-q[0],p[1]-q[1])||1;return[p[0]+(p[0]-q[0])/l*k,p[1]+(p[1]-q[1])/l*k]};
  m.unshift(out(m[0],m[1],3));m.push(out(m[m.length-1],m[m.length-2],3));
  let len=0;for(let i=1;i<m.length;i++)len+=Math.hypot(m[i][0]-m[i-1][0],m[i][1]-m[i-1][1]);
  const line=new Path2D("M"+m.map(p=>p[0]+" "+p[1]).join("L"));
  const edge=document.createElementNS("http://www.w3.org/2000/svg","path");edge.setAttribute("d",d);
  return{path:new Path2D(d),line,m,len,width,edge:edge.getTotalLength()};
});
const stars=STARS.map(([d,x,y])=>({path:new Path2D(d),x,y}));
const clamp=x=>x<0?0:x>1?1:x, ease=x=>x<.5?2*x*x:1-(2-2*x)**2/2, seg=(p,a,b)=>ease(clamp((p-a)/(b-a)));
// The pale logo uses solid mixed colours: see-through shapes would darken where they overlap.
const mix=(a,b,k)=>"#"+[1,3,5].map(i=>Math.round(parseInt(a.slice(i,i+2),16)*(1-k)+parseInt(b.slice(i,i+2),16)*k).toString(16).padStart(2,"0")).join("");
/* ---------- the pen ---------- */
const DRAW=1350,TURN=1200,LARGE=96;                 // ms, ms for each gold point, dp
// One pen, one stroke at a time: the arch from right to left, the right side, the left side,
// then once round the ring, so the circle closes last. Numbers = PARTS order.
const ORDER=[0,2,4,6,1,3,5,10,11,12,9,8,7],POINTS=[1,0,2];   // points: right, top, left
// Time of each stroke and of the short glide to the next one. Longer strokes get more time.
const STROKES=(()=>{const out=[];let at=0,prev=null;
  for(const i of ORDER){const s=parts[i],from=s.m[0],d=prev?Math.hypot(from[0]-prev[0],from[1]-prev[1]):0,glide=prev?Math.max(d>15?40:0,6+d*.35):0,len=9+s.len;
    out.push({i,a:at+glide,b:at+glide+len,from:prev,to:from,g:at});at+=glide+len;prev=s.m[s.m.length-1]}
  return out.map(k=>({...k,a:k.a/at*.88,b:k.b/at*.88,g:k.g/at*.88}))})();
// Position on the middle line by length, so the pen tip stays exactly on the ink.
function along(s,q){if(!s.d){s.d=[0];for(let i=1;i<s.m.length;i++)s.d.push(s.d[i-1]+Math.hypot(s.m[i][0]-s.m[i-1][0],s.m[i][1]-s.m[i-1][1]))}
  const d=q*s.d[s.d.length-1];let i=1;while(i<s.d.length-1&&s.d[i]<d)i++;return i-1+(d-s.d[i-1])/(s.d[i]-s.d[i-1]||1)}
// Draws the logo at time t in ms. Two layers: the logo, and the gold points on top.
function draw(c,t,size,col,still){
  c.save();c.scale(size/100,size/100);
  const all=(g,o)=>{c.fillStyle=g;parts.forEach(s=>c.fill(s.path));c.fillStyle=o;stars.forEach(s=>c.fill(s.path))};
  const point=(s,alpha,k)=>{c.save();c.globalAlpha=alpha;c.fillStyle=col.o;c.translate(s.x,s.y);c.scale(k,k);c.translate(-s.x,-s.y);c.fill(s.path);c.restore()};
  if(still||t<0||t>=DRAW){
    all(col.pg,col.po);if(still||t>=0)all(col.g,col.o);
    // Long wait: the logo rests complete and one gold point at a time swells softly.
    if(!still&&t>=DRAW){const k=(t-DRAW)/TURN,i=Math.floor(k)%3,v=Math.sin(Math.PI*(k%1))**2,s=stars[POINTS[i]];const small=size<LARGE;point(s,(small?.5:.35)*v,1+(small?.9:.8)*v);point(s,1,1+(small?.7:.35)*v)}
    c.restore();return}
  const p=t/DRAW;let nib=null;
  all(col.pg,col.po);
  const lin=(a,b)=>clamp((p-a)/(b-a)),soft=x=>x*x*(3-2*x);
  for(const k of STROKES){const s=parts[k.i],q=lin(k.a,k.b);
    if(q<=0){if(k.from&&p>k.g){const g=soft(lin(k.g,k.a));nib=[k.from[0]+(k.to[0]-k.from[0])*g,k.from[1]+(k.to[1]-k.from[1])*g]}break}
    if(q>=1){c.fillStyle=col.g;c.fill(s.path)}
    else{c.save();c.clip(s.path);c.strokeStyle=col.g;c.lineWidth=s.width;c.setLineDash([s.len*q,s.len*2]);c.stroke(s.line);c.restore()}
    const x=along(s,q),j=Math.floor(x),u=s.m[j],v=s.m[Math.min(j+1,s.m.length-1)];nib=q<1||p<.88?[u[0]+(v[0]-u[0])*(x-j),u[1]+(v[1]-u[1])*(x-j)]:null}
  // The pen tip has the shape of the gold points, so the pen seems to leave them behind.
  if(nib&&size>=LARGE){c.save();c.fillStyle=col.o;c.translate(nib[0]-50,nib[1]-22);c.fill(stars[0].path);c.restore()}
  POINTS.forEach((n,i)=>{const q=seg(p,.86+i*.035,.93+i*.035);if(q>0)point(stars[n],q,.5+.5*q)});
  c.restore();
}
/* ---------- play once ---------- */
const img=document.querySelector("[data-pen]");
if(img&&"IntersectionObserver" in window&&!matchMedia("(prefers-reduced-motion: reduce)").matches){
  const size=112,ratio=Math.min(3,devicePixelRatio||1),bg=matchMedia("(prefers-color-scheme: dark)").matches?"#063d2c":"#075039";
  const col={g:"#75CE8D",o:"#D7B36B",pg:mix(bg,"#75CE8D",.32),po:mix(bg,"#D7B36B",.32)};
  const cv=document.createElement("canvas"),ctx=cv.getContext("2d");
  cv.width=cv.height=size*ratio;cv.style.cssText=`width:${size}px;height:${size}px;display:block`;cv.setAttribute("aria-hidden","true");
  const paint=t=>{ctx.setTransform(ratio,0,0,ratio,0,0);ctx.clearRect(0,0,size,size);draw(ctx,t,size,col)};
  paint(-1);img.replaceWith(cv);
  addEventListener("beforeprint",()=>cv.replaceWith(img));
  const seen=new IntersectionObserver(([entry])=>{
    if(!entry.isIntersecting)return;
    seen.disconnect();let start;
    requestAnimationFrame(function step(now){start??=now;const t=now-start;if(t<DRAW){paint(t);requestAnimationFrame(step)}else cv.replaceWith(img)});
  },{threshold:.8});
  seen.observe(cv);
}
}
