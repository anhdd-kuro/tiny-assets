// Build the renderer and the native --qa bundle before running. Both windows stay visible.
import assert from 'node:assert/strict';
import { spawn, execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { createInterface } from 'node:readline';
import { mkdir, mkdtemp, readFile, readdir, rm, writeFile, cp } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { setTimeout as wait } from 'node:timers/promises';
import { build } from 'esbuild';
import { fixtures } from './fixtures.ts';
import { DEFAULT_SETTINGS } from '../src/main/features/settings/store.ts';

const dir = await mkdtemp(join(tmpdir(),'tiny-gui-'));
const electron: string = createRequire(import.meta.url)('electron');
const entry = join(dir,'driver.cjs');
const binary = (name:string) => join(import.meta.dirname, name==='Rust'?'bin/rust':'bin','Tiny Assets QA.app/Contents/MacOS/tiny-assets');
function rss(pid: number) {
  const rows = execFileSync('/bin/ps',['-axo','pid=,ppid=,rss='],{encoding:'utf8'})
    .trim().split('\n').map(row => row.trim().split(/\s+/).map(Number));
  const tree = new Set([pid]);
  let size;
  do {
    size = tree.size;
    for (const [id,parent] of rows) if (tree.has(parent)) tree.add(id);
  } while (tree.size !== size);
  const mb = rows.reduce((sum,[id,,kb]) => sum + (tree.has(id) ? kb : 0),0)/1024;
  assert(mb>0);
  return mb;
}
const median = (values:number[]) => values.sort((a,b)=>a-b)[Math.floor(values.length/2)];
async function measure(name:string, round:number) {
  const folder = join(dir, name+round);
  const profile = join(folder,'Tiny PNG'), output = join(folder,'output');
  await mkdir(profile,{recursive:true});
  await mkdir(output);
  await cp(join(dir,'input'), join(folder,'input'),{recursive:true});
  await writeFile(join(profile,'settings.json'),JSON.stringify({...DEFAULT_SETTINGS, notificationsEnabled:false,
    cornerMode:'nearby', outputDirectory:output, overwrite:false, s3Enabled:false, watchEnabled:false}));
  const start = performance.now();
  const child = spawn(name==='Electron'?electron:binary(name), name==='Electron'?[entry]:[],{
    env:{...process.env,ELECTRON_RUN_AS_NODE:undefined,TA_BENCH_DIR:folder,TINY_ASSETS_DATA:profile,TINY_ASSETS_QA_DROP:undefined},
    stdio:['pipe','pipe','inherit']});
  const exited = new Promise(resolve=>child.once('exit',resolve));
  const kill = setTimeout(()=>child.kill('SIGKILL'),45000);
  let peak=0;
  let timer: NodeJS.Timeout | undefined;
  try {
    const lines=createInterface({input:child.stdout});
    let ready=0,go=0,idle=0;
    for await (const line of lines) {
      if (line==='TA_READY') {
        ready=performance.now()-start;
        await wait(1500);
        const samples=[];
        for (let i=0;i<5;i++) { samples.push(rss(child.pid!)); await wait(100); }
        idle=median(samples);
        timer=setInterval(()=>{peak=Math.max(peak,rss(child.pid!));},100);
        go=performance.now();
        child.stdin.write('go\n');
      }
      if (line==='TA_DONE') {
        const ms=performance.now()-go;
        clearInterval(timer);
        peak=Math.max(peak,rss(child.pid!));
        child.stdin.end('quit\n');
        assert.equal(await exited,0);
        assert.equal((await readdir(output)).length,4);
        const result={name,round,readyMs:Math.round(ready),idleMiB:+idle.toFixed(1),batchMs:Math.round(ms),peakMiB:+peak.toFixed(1)};
        console.log(JSON.stringify(result));
        return result;
      }
    }
    throw Error(name+' exited without completing GUI run');
  } finally {
    clearTimeout(kill); clearInterval(timer);
    if (child.exitCode===null && child.signalCode===null) child.kill('SIGKILL');
  }
}
try {
  await build({entryPoints:['prototype/bench-electron.ts'],bundle:true,platform:'node',external:['electron'],outfile:entry});
  await mkdir(join(dir,'input'));
  await fixtures(join(dir,'input'));
  const names=process.argv.includes('--rust') ? ['Electron','Blood','Rust'] : ['Electron','Blood'];
  const runs: Awaited<ReturnType<typeof measure>>[] = [];
  for (let round=1;round<=3;round++) {
    for (const name of names) runs.push(await measure(name,round));
    const folder = join(dir,'Electron'+round,'output');
    for (const file of await readdir(folder)) {
      const expected = await readFile(join(folder,file));
      for (const name of names.filter(n=>n!=='Electron'))
        assert(expected.equals(await readFile(join(dir,name+round,'output',file))), name+' differs on '+file);
    }
    console.log('Identical outputs for all four images');
    names.push(names.shift()!);
  }
  console.table(names.map(name => {
    const samples=runs.filter(r=>r.name===name);
    return { name, readyMs:median(samples.map(r=>r.readyMs)), idleMiB:median(samples.map(r=>r.idleMiB)),
      batchMs:median(samples.map(r=>r.batchMs)), peakMiB:median(samples.map(r=>r.peakMiB)) };
  }));
} finally { await rm(dir,{recursive:true,force:true}); }
