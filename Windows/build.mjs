import {readFileSync as read, writeFileSync as write, mkdirSync} from 'node:fs'
import {createHash} from 'node:crypto'
import {execFileSync} from 'node:child_process'
import {existsSync} from 'node:fs'
mkdirSync('../dist',{recursive:true})
const lib='node_modules/@mediapipe/tasks-vision/'
if(!existsSync('pose.task')) execFileSync('curl',['-fsSL','https://storage.googleapis.com/mediapipe-models/pose_landmarker/pose_landmarker_lite/float16/1/pose_landmarker_lite.task','-o','pose.task'])
const model=read('pose.task')
if(createHash('sha256').update(model).digest('hex')!=='59929e1d1ee95287735ddd833b19cf4ac46d29bc7afddbbf6753c459690d574a') throw Error('Unexpected pose model')
const pack = {model:model.toString('base64'),wasm:read(lib+'wasm/vision_wasm_internal.wasm','base64'),loader:read(lib+'wasm/vision_wasm_internal.js','base64')}
write('../dist/bundle.js','var exports={};\n'+read(lib+'vision_bundle.cjs','utf8')+'\nconst assets='+JSON.stringify(pack)+';')
execFileSync('makensis',['-V2','installer.nsi'],{stdio:'inherit'})
