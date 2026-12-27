import fs from 'node:fs'
import path from 'node:path'
import {fileURLToPath} from 'node:url'
import {setTimeout as wait} from 'node:timers/promises'
import {usage} from './quota.mjs'
process.chdir(path.dirname(fileURLToPath(import.meta.url)))
const port=Number(process.argv[2])
const art=['wall','pet'].map(k=>'data:image/png;base64,'+fs.readFileSync(k+'.png').toString('base64'))
const install=fs.readFileSync('dragon.js','utf8').trim()+'(...'+JSON.stringify(art)+');true'
let last=0,cache=null,pending,dead=0,ready=false
const sockets=new Map()
async function connect(t){
const ws=new WebSocket(t.webSocketDebuggerUrl)
await new Promise((ok,no)=>{
 const timer=setTimeout(()=>{no(Error('主题连接超时'));ws.close()},5000)
 ws.onopen=()=>{clearTimeout(timer);ok()}
 ws.onerror=()=>{clearTimeout(timer);no(Error('主题连接中断'))}
})
let seq=0
const calls=new Map()
ws.onmessage=e=>{const r=JSON.parse(e.data);calls.get(r.id)?.(r)}
function disconnect(){
 if(sockets.get(t.id)===run)sockets.delete(t.id)
 for(const reply of calls.values())reply({error:true})
}
ws.onclose=disconnect
const run=expression=>new Promise((ok,no)=>{
 const id=++seq, timer=setTimeout(()=>{calls.delete(id);disconnect();ws.close();no(Error('timeout'))},9000)
 calls.set(id,r=>{calls.delete(id);clearTimeout(timer);if(r.result?.exceptionDetails||r.error)no(Error('theme load failed'));else ok(r.result?.result?.value)})
 ws.send(JSON.stringify({id,method:'Runtime.evaluate',params:{expression,returnByValue:true}}))
})
sockets.set(t.id,run);return run
}
async function check(t){
const run=sockets.get(t.id)||await connect(t)
const s=await run('(()=>{if(!document.body)return -1;let a=window.__dragon;if(!a)return 0;if(!document.getElementById("dragon-pal")||!document.getElementById("xlb-rails")||a.themeVersion!=="glass-header-1"){a.dispose();return 0}if(a.request){const force=a.request==="refresh";a.request=false;return force?3:2}return 1})()')
if(s===0){await run(install);return}
if(s>0&&!ready){console.log('已生效 · 小龙宝');ready=true}
if(s===2||s===3){
 if(!pending&&(s===3||!cache||Date.now()-last>10000)){
  pending=usage().then(x=>{
   if(x){last=Date.now();cache=x}
   return x??null
  }).catch(()=>null).finally(()=>{pending=null})
 }
 const data=pending?await pending:cache
 await run('window.__dragon?.update('+JSON.stringify(data)+')')
}
}
while(dead<6){
try{const list=await (await fetch('http://127.0.0.1:'+port+'/json/list',{signal:AbortSignal.timeout(1800)})).json()
dead=0
for(const t of list)if(t.type==='page'&&t.webSocketDebuggerUrl?.startsWith('ws://127.0.0.1:'+port+'/')&&/^app:\/\//.test(t.url))await check(t).catch(err=>console.error(String(err?.message||'主题连接中断').slice(0,60)))
}catch{dead++}
await wait(800)
}
process.exit()

