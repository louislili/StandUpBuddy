'use strict'
const el = id => document.getElementById(id)
const video = document.querySelector('video'), canvas = document.querySelector('canvas')
const ctx = canvas.getContext('2d')
let detector, stream, audio, deadline, run=0, active=false, last, elapsed, base, upSince
function schedule(){
  deadline = Date.now()+Number(el('interval').value)*60000
  el('next').textContent='下次提醒 '+new Date(deadline).toLocaleTimeString()
}
function beep(){
  if(!audio)return
  const osc=audio.createOscillator(), gain=audio.createGain()
  osc.frequency.value=780
  gain.gain.value=.12
  gain.gain.exponentialRampToValueAtTime(.001,audio.currentTime+.55)
  osc.connect(gain).connect(audio.destination)
  osc.start();osc.stop(audio.currentTime+.6)
}
function unlock(){
  audio ||= new AudioContext()
  audio.resume()
}
function remind(){
  if(active||Date.now()<deadline)return
  schedule()
  beep()
  document.title=el('title').textContent='该站起来了！'
  if(window.Notification && Notification.permission==='granted'){
    try{new Notification('该站起来了！',{body:'站满一分钟，给自己一点掌声。'})}catch{}
  }else window.alert('该站起来了！给自己一分钟。')
}
el('interval').onchange=()=>{unlock();schedule()}
schedule()
setInterval(remind,1000)
function finish(message){
  active=false;run++
  stream?.getTracks().forEach(t=>t.stop())
  stream=null;video.srcObject=null;el('stage').hidden=true
  el('start').disabled=false;el('manual').hidden=false;el('stop').hidden=true
  el('title').textContent=document.title='站起来'
  el('status').textContent=message
  schedule()
}
function celebrate(){
  finish('挑战完成！你站满了一分钟。')
  el('title').textContent='太棒了，站满 60 秒！'
  for(let i=0;i<85;i++){
    const bit=document.createElement('i')
    bit.style.left=Math.random()*100+'%'
    bit.style.background=['#62f6ce','#ffc945','#fc6699'][i%3]
    document.body.appendChild(bit)
    bit.animate([{transform:'translateY(0)'},{transform:'translateY(110vh) rotate(540deg)'}],1200+1800*Math.random()).onfinish=()=>bit.remove()
  }
}
function progress(){
  el('seconds').textContent=Math.max(0,Math.ceil(60-elapsed))
  el('dial').style.setProperty('--p',Math.min(elapsed/60*100,100)+'%')
}
function unpack(name){
  return Uint8Array.from(atob(assets[name]),c=>c.charCodeAt(0))
}
async function createDetector(){
  const url=(key,type)=>URL.createObjectURL(new Blob([unpack(key)],{type}))
  const wasmLoaderPath=url('loader','text/javascript'), wasmBinaryPath=url('wasm','application/wasm')
  try{
    return await exports.PoseLandmarker.createFromOptions({wasmLoaderPath,wasmBinaryPath},{
      baseOptions:{modelAssetBuffer:unpack('model')},runningMode:'VIDEO',numPoses:1
    })
  }finally{
    URL.revokeObjectURL(wasmLoaderPath);URL.revokeObjectURL(wasmBinaryPath)
  }
}
function standing(points,now){
  ctx.clearRect(0,0,canvas.width,canvas.height)
  const visible=i=>points?.[i]?.visibility>.55
  if(!visible(11)||!visible(12)){
    el('status').textContent='请让双肩回到画面中'
    upSince=0;return false
  }
  ctx.strokeStyle='#53f5cf';ctx.lineWidth=5
  for(const [a,b] of [[11,12],[11,13],[13,15],[12,14],[14,16],[11,23],[12,24],[23,24],[23,25],[24,26],[25,27],[26,28]]){
    if(!visible(a)||!visible(b))continue
    ctx.beginPath();ctx.moveTo(points[a].x*canvas.width,points[a].y*canvas.height)
    ctx.lineTo(points[b].x*canvas.width,points[b].y*canvas.height);ctx.stroke()
  }
  const y=(points[11].y+points[12].y)/2
  const w=Math.abs(points[11].x-points[12].x)*canvas.width/canvas.height
  if(!base)base={y,w,time:now}
  if(now-base.time<1400){
    base.y=base.y*.85+y*.15;base.w=base.w*.85+w*.15
    el('status').textContent='请坐稳，正在记录肩膀高度…';return false
  }
  if(base.y-y>Math.max(.08,.39*base.w))upSince ||= now
  else upSince=0
  const up=upSince>0 && now-upSince>450
  el('status').textContent=up?'保持站立，正在计时':'请站起来，双肩保持在画面内'
  return up
}
async function start(manual){
  if(active)return
  unlock()
  const id=++run
  active=true;elapsed=upSince=0;base=null;progress()
  el('start').disabled=true;el('manual').hidden=true;el('stop').hidden=false
  el('title').textContent=manual?'手动计时':'站立挑战'
  el('status').textContent=manual?'本轮不使用摄像头':'正在加载本地识别模型…'
  if(!manual){
    try{
      detector ||= await createDetector()
      if(id!==run)return
      const media=await navigator.mediaDevices.getUserMedia({video:{width:640,height:480},audio:false})
      if(id!==run){media.getTracks().forEach(t=>t.stop());return}
      stream=media;video.srcObject=stream;el('stage').hidden=false
      await video.play()
      if(id!==run)return
      canvas.width=video.videoWidth;canvas.height=video.videoHeight
      el('stage').style.aspectRatio=canvas.width+'/'+canvas.height
    }catch(e){if(id===run)finish('无法启动识别，请检查摄像头权限或选择手动计时。');console.error(e);return}
  }
  last=performance.now()
  function tick(){
    if(id!==run)return
    const now=performance.now(),delta=(now-last)/1000;last=now
    try{
      if(!manual&&(!stream.active||video.readyState<2))return finish('摄像头已断开')
      if(manual||standing(detector.detectForVideo(video,now).landmarks[0],now)){
        const old=Math.floor(elapsed/20)
        elapsed+=manual?delta:Math.min(.3,delta)
        if(Math.floor(elapsed/20)>old)beep()
        progress()
      }
      if(elapsed>=60)return celebrate()
      setTimeout(tick,90)
    }catch(e){finish('识别中断，请重试。');console.error(e)}
  }
  tick()
}
el('start').onclick=()=>start(false)
el('manual').onclick=()=>start(true)
el('stop').onclick=()=>finish('已结束，随时可以再来一次。')
window.addEventListener('pagehide',()=>finish('已结束'))
