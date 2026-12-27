import {spawn} from 'node:child_process'
import {createInterface} from 'node:readline'
export async function usage(){
return new Promise(resolve=>{
let child,finished=false
try{child=spawn(process.env.XLB_CLI,['app-server','--listen','stdio://'],{windowsHide:true,stdio:['pipe','pipe','ignore']})}
catch{return resolve(null)}
const done=v=>{
 if(finished)return
 finished=true
 clearTimeout(timer)
 resolve(v)
 if(!child.stdin.destroyed)child.stdin.end()
 if(child.pid&&child.exitCode===null&&child.signalCode===null&&!child.killed)child.kill()
}
const timer=setTimeout(()=>done(null),18000)
child.on('error',()=>done(null));child.once('close',()=>done(null))
child.stdin.on('error',()=>done(null))
const send=x=>child.stdin.write(JSON.stringify(x)+'\n')
createInterface({input:child.stdout}).on('error',()=>done(null)).on('line',line=>{
if(finished)return
let r;try{r=JSON.parse(line)}catch{return}
if(!r)return
if(r.id===1&&r.error)return done(null)
if(r.id===1){send({method:'initialized'});send({method:'account/rateLimits/read',id:2,params:{}})}
if(r.id===2){const q=r.result?.rateLimitsByLimitId?.codex??r.result?.rateLimits
const rows=[q?.primary,q?.secondary].filter(a=>Number.isFinite(a?.usedPercent)).map(a=>({min:a.windowDurationMins,used:a.usedPercent,reset:a.resetsAt}))
done(rows.length?{rows,time:Date.now()}:null)}
})
send({id:1,method:'initialize',params:{clientInfo:{name:'dragon_quota',title:'小龙宝',version:'1.0.0'}}})
})}
