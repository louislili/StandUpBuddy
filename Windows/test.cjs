const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const elements={}, noop=()=>{}
const ctx={
  document:{
    getElementById:id=>elements[id]??={value:'30',style:{setProperty:noop}},
    querySelector:()=>({getContext:()=>({clearRect:noop,beginPath:noop,moveTo:noop,lineTo:noop,stroke:noop}),width:640,height:480})
  },
  window:{addEventListener:noop},setInterval:noop
}
vm.runInNewContext(fs.readFileSync('app.js','utf8'),ctx)
const pose=y=>Array.from({length:13},(_,i)=>({x:i===11?.4:.6,y,visibility:1}))
assert.equal(ctx.standing(pose(.6),100),false)
assert.equal(ctx.standing(pose(.6),1700),false)
assert.equal(ctx.standing(pose(.3),2000),false)
assert.equal(ctx.standing(pose(.3),2600),true)
assert.equal(ctx.standing([],2700),false)
assert.equal(ctx.standing(pose(.6),2800),false)
vm.runInNewContext('elapsed=19.9;progress()',ctx)
assert.equal(elements.seconds.textContent,41)
vm.runInNewContext('elapsed=60;progress()',ctx)
assert.equal(elements.seconds.textContent,0)
console.log('Pose transitions and timer passed')
