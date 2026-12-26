import json, os, pathlib, plistlib, re, shutil, socket, subprocess, sys, time
prog=pathlib.Path(sys.argv[1]).resolve();app=pathlib.Path('/Applications/Top Frame.app');mac=app/'Contents/MacOS';mac.mkdir(parents=True,exist_ok=True);shutil.copy(prog,mac/'barwatch')
(app/'Contents/Info.plist').write_bytes(plistlib.dumps({"CFBundleIdentifier":"io.github.ollama123.barwatch","CFBundleName":"Top Frame","CFBundleExecutable":"barwatch","CFBundlePackageType":"APPL","CFBundleVersion":"1","LSUIElement":True}))
subprocess.run(['codesign','-s','-','-f',str(app)])
exe=str(mac/'barwatch');work=pathlib.Path('/tmp/times');shutil.rmtree(work,ignore_errors=True);work.mkdir()
def run(name,extra,n,kinds):
    env=dict(os.environ,TOPFRAME_CONFIG_DIR=str(work/'config'),TOPFRAME_SOCK=str(work/'socket'),TOPFRAME_NO_WELCOME='1',TOPFRAME_ISOLATED='1',TOPFRAME_KEEP_OPEN='1',**extra)
    log=open(work/'log','w');t0=time.time();p=subprocess.Popen([exe],env=env,stdout=log,stderr=log)
    def ask(cmd,args=None):
        s=socket.socket(socket.AF_UNIX);s.settimeout(30);s.connect(env['TOPFRAME_SOCK']);s.sendall((json.dumps({'v':1,'cmd':cmd,'args':args})+'\n').encode());return json.loads(s.makefile().readline())
    while True:
        try:ask('ping');break
        except OSError:time.sleep(.01)
    time.sleep(6)
    def use(what,secs=20):
        def all():
            o={}
            for l in subprocess.run(['ps','-axo','pid,ppid,rss,time,comm'],capture_output=True,text=True).stdout.splitlines()[1:]:
                a=l.split(None,4);m,sec=a[3].rsplit(':',1);o[int(a[0])]=(int(a[2])//1024,(sum(int(x)*60**(i+1) for i,x in enumerate(reversed(m.split(':'))))+float(sec)),a[4])
            return o
        a=all();time.sleep(secs);b=all()
        print(f'** {what}, {secs} s: '+'; '.join(f'{v[2].split("/")[-1][:40]} cpu {(v[1]-a.get(k,(0,0,0))[1])/secs*1000:.0f} ms/s rss {v[0]} MB' for k,v in b.items() if 'barwatch' in v[2] or 'WebKit' in v[2] or (v[1]-a.get(k,(0,0,0))[1])/secs>.01),flush=True)
        t=subprocess.run(['top','-l','2','-s','10','-stats','pid,command,cpu,idlew,power,mem'],capture_output=True,text=True).stdout.split('Processes:')[-1]
        print('\n'.join('   top '+l for l in t.splitlines() if 'barwatch' in l or 'WebKit' in l or 'COMMAND' in l),flush=True)
    for kind in kinds:
        for i in range(n):
            ask('cli',{'action':kind,'arg':''});time.sleep(3);subprocess.run(['pkill','-f','--','--ui']);time.sleep(1.2)
    p.terminate();p.wait();time.sleep(1)
    print(f'\n===== {name}: process start {t0*1000:.0f}')
    rows=[(m[1],float(m[2]),m[3]) for m in re.finditer(r'MARK (\d+) ([\d.]+) (.*)',open(work/'log').read())]
    base=t0*1000;shown=[]
    first=True;count=0
    for pid,t,w in rows:
        if w=='OPEN':base=t;count+=1;print(f'-- open {count}')
        if w=='SHOWN':shown.append(round(t-base))
        if count==3 and t-base<8000:print(f'{t-base:8.1f} {pid} {w[:700]}')
    print('SHOWN after',shown,'median of the last five',sorted(shown[1:])[2] if len(shown)>5 else None,flush=True)
subprocess.run('sw_vers; sysctl -n hw.ncpu machdep.cpu.brand_string',shell=True)
run('base',{},6,['open'])
run('early',{'EXP_EARLY': '1'},6,['open'])
run('early+nolean',{'EXP_EARLY': '1', 'EXP_NOLEAN': '1'},6,['open'])
run('early keep-accel',{'EXP_EARLY': '1', 'EXP_SKIP': 'AcceleratedDrawingEnabled'},6,['open'])
run('early keep-60',{'EXP_EARLY': '1', 'EXP_SKIP': 'PreferPageRenderingUpdatesNear60FPSEnabled'},6,['open'])
run('early no-corner',{'EXP_EARLY': '1', 'EXP_SKIP': 'CSSCornerShapeEnabled'},6,['open'])
run('keep-accel',{'EXP_SKIP': 'AcceleratedDrawingEnabled'},6,['open'])
run('nolean',{'EXP_NOLEAN': '1'},6,['open'])
run('base again',{},6,['open'])
run('early again',{'EXP_EARLY': '1'},6,['open'])
