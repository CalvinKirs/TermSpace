"""Measure only processes belonging to an isolated TermSpace fixture."""
import json,os,pathlib,re,shutil,subprocess as sp,sys,time,uuid
root=pathlib.Path(__file__).resolve().parent.parent
app=root/'.build/TermSpace.app/Contents/MacOS/TermSpace'
tmux=shutil.which('tmux')
def mem(pid):
    p=sp.run(['vmmap','-summary',str(pid)],stdout=sp.PIPE,stderr=sp.STDOUT,text=True)
    match=re.search(r'Physical footprint:\s*([\d.]+)([BKMG])',p.stdout)
    if not match: raise ValueError(p.stdout[:300])
    return round(float(match[1])*1024**('BKMG'.index(match[2])-2),2)
def bench(count):
    token=str(uuid.uuid4()).upper()
    name='ts-bench-'+token
    space=str(uuid.uuid4()).upper()
    folder=pathlib.Path(os.environ['TMPDIR'])/name
    folder.mkdir(mode=0o700)
    cmd=[tmux,'-L',name,'-f',str(root/'Resources/tmux.conf')]
    def mux(*args):
        return sp.check_output(cmd+list(args),text=True).strip()
    process=None
    try:
        if count:
            mux('new-session','-d','-s',space,'-x','155','-y','42','-c',str(folder))
            for i in range(count-1):
                mux('split-window','-h' if not i%2 else '-v','-c',str(folder))
            (folder/'spaces.json').write_text(json.dumps(dict(items=[dict(id=space,name='Local Workspace',path=str(folder),favorite=False,protected=False,group='')],selected=space,collapsed=[],shortcuts=False,
                phosphorSidebar=os.getenv('PHOSPHOR')=='1')))
        process=sp.Popen([str(app),'--benchmark',token])
        def settle(n):
            end=time.monotonic()+n
            while time.monotonic()<end:
                if process.poll()!=None: raise Exception('app exited')
                time.sleep(.05)
        def measure(note):
            stats={'app':mem(process.pid)}
            if count:
                stats['server']=mem(mux('display','-p','#{pid}'))
                stats['client']=mem(mux('list-clients','-F','#{client_pid}'))
            stats['total']=round(sum(stats.values()),2)
            if count:
                stats['shells']=list(map(mem,mux('list-panes','-F','#{pane_pid}').splitlines()))
                stats['lines']=mux('list-panes','-F','#{history_size}').splitlines()
            print(count,note,stats,flush=True)
        print('started',count,process.pid,token,flush=True)
        settle(float(os.getenv("SETTLE","60")))
        measure('idle')
        if count==4:
            other=str(uuid.uuid4()).upper()
            mux('new-session','-d','-s',other,'-c',str(folder))
            tty=mux('list-clients','-F','#{client_tty}')
            for _ in range(30):
                mux('switch-client','-c',tty,'-t',other)
                settle(.07)
                mux('switch-client','-c',tty,'-t',space)
                settle(.07)
            mux('kill-session','-t',other)
            settle(float(os.getenv("SETTLE","60")))
            measure('workspace-switch')
            for pane in mux('list-panes','-F','#{pane_id}').splitlines():
                mux('send-keys','-t',pane,'seq 1 6500','Enter')
            for n in range(60): mux('select-pane','-t',':.+')
            settle(float(os.getenv("SETTLE","60")))
            measure('output-switch')
    finally:
        if process: process.terminate(); process.wait()
        if count: sp.run(cmd+['kill-server'],stderr=sp.DEVNULL)
        shutil.rmtree(folder,ignore_errors=True)
if __name__=='__main__': bench(int(sys.argv[1]))
