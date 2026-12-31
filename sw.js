/* نسخة الآيفون: كل الملفات محفوظة على الجهاز فيعمل البرنامج دون إنترنت، وتُستبدل كاملة مع كل إصدار */
const N="6",C="almaher-"+N,F=["lib/pdf.min.js","lib/pdf.worker.min.js","lib/pptx.min.js","manifest.webmanifest","icons/180.png","icons/192.png"];
addEventListener("install",e=>e.waitUntil((async()=>{
  const c=await caches.open(C),r=await fetch("index.html?v="+N,{cache:"reload"}),t=await r.text();
  /* لا يُعتمد الإصدار إن وصلت من الشبكة صفحة أقدم منه؛ تُعاد المحاولة لاحقًا */
  if(!r.ok||!t.includes('<meta name="b" content="'+N+'">')){await caches.delete(C);throw new Error("stale")}
  await c.put("./",new Response(t,{headers:{"Content-Type":"text/html; charset=utf-8"}}));
  await c.addAll(F.map(u=>new Request(u,{cache:"reload"})));await skipWaiting()})()));
addEventListener("activate",e=>e.waitUntil(caches.keys().then(k=>Promise.all(k.filter(x=>x.startsWith("almaher-")&&x!==C).map(x=>caches.delete(x)))).then(()=>clients.claim())));
addEventListener("fetch",e=>{const r=e.request,u=new URL(r.url);if(r.method!=="GET"||!u.href.startsWith(registration.scope))return;
  if(r.mode==="navigate"){e.respondWith(caches.match("./",{cacheName:C}).then(x=>x||fetch(r)));return}
  e.respondWith(caches.match(r,{cacheName:C,ignoreSearch:true}).then(x=>x||fetch(r)))});
