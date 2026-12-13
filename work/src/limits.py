"""Read provider usage only. Never return conversation text, commands or account identifiers."""
import re,json,subprocess,threading,datetime,time
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor, as_completed
import importlib.util
_spec=importlib.util.spec_from_file_location('trio_library',Path(__file__).with_name('library.py'))
library=importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(library)

def codex_snapshot():
    # Stdio only. No chat creation, prompt, background daemon, token read or network listener.
    cli=library.BIN['Codex']
    p=subprocess.Popen([str(cli),'app-server','--stdio'],stdin=subprocess.PIPE,
                       stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,cwd='/',text=True)
    stop=threading.Timer(12,p.kill)
    stop.start()
    def send(message):
        p.stdin.write(json.dumps(message)+'\n')
        p.stdin.flush()
    def reply(number):
        for line in p.stdout:
            packet=json.loads(line)
            if packet.get('id')==number and 'method' not in packet:
                if 'result' not in packet: raise RuntimeError('Usage unavailable')
                return packet['result']
        raise RuntimeError('Unable to retrieve current Codex limits.')
    try:
        send({'id':1,'method':'initialize','params':{'clientInfo':{'name':'trio','title':'Trio','version':'2.4'}}})
        reply(1)
        send({'method':'initialized','params':{}})
        send({'id':2,'method':'account/rateLimits/read','params':None})
        return reply(2)
    finally:
        stop.cancel()
        try:p.stdin.close()
        except OSError:pass
        try:p.wait(timeout=1)
        except subprocess.TimeoutExpired:
            p.terminate()
            try:p.wait(timeout=1)
            except subprocess.TimeoutExpired:p.kill();p.wait()
        p.stdout.close()


def codex_rows(report):
    rows=[]
    stamp=datetime.datetime.now(datetime.timezone.utc).isoformat(timespec='seconds')
    buckets=report.get('rateLimitsByLimitId') or {}
    if report.get('rateLimits'):
        head=report['rateLimits']
        main=head.get('limitId') or 'codex'
        buckets={main:head,**buckets}
    for key,v in buckets.items():
        if not isinstance(v,dict): continue
        for slot in ('primary','secondary'):
            val=v.get(slot)
            if not val or not isinstance(val.get('usedPercent'),(int,float)):continue
            minutes=val.get('windowDurationMins')
            label={300:'5 hours',10080:'Weekly',1440:'Daily'}.get(minutes,str(minutes)+' min' if minutes else slot.capitalize())
            reset=val.get('resetsAt')
            prefix=(v.get('limitName') or key)+' · ' if key!='codex' else ''
            remaining=max(0,min(100,100-val['usedPercent']))
            rows.append(dict(name=prefix+label,percent=remaining if not reset or reset>time.time() else None,reset=reset,stamp=stamp))
    return rows

def codex():
    return codex_rows(codex_snapshot())

def agy():
    r=subprocess.run([str(library.AGY),'usage','--json'],capture_output=True,timeout=55,text=True)
    lines=json.loads(r.stdout)['response'].splitlines()
    rows=[]
    for line in lines:
        parts=line.strip().split('\t')
        if len(parts)!=4 or not re.fullmatch(r'[0-9.]+%',parts[2]):continue
        name,window,pct,stamp=parts
        reset=int(datetime.datetime.fromisoformat(stamp.replace('Z','+00:00')).timestamp())
        name=name.replace(' Models','').replace('Claude and GPT models','Claude & GPT')
        window=window.replace(' Limit Remaining','').replace('Five Hour','5 hours')
        rows.append(dict(name=name+' · '+window,percent=float(pct[:-1]),reset=reset,stamp=datetime.datetime.now(datetime.timezone.utc).isoformat(timespec='seconds')))
    return rows
def snapshots():
    """Report each account as soon as it is ready, even if the other times out."""
    with ThreadPoolExecutor(max_workers=2) as pool:
        pending={pool.submit(codex):'Codex',pool.submit(agy):'Antigravity'}
        for task in as_completed(pending):
            try:rows=task.result()
            except Exception:rows=[]
            yield {pending[task]:rows}

if __name__=='__main__':
    for report in snapshots():print(json.dumps(report),flush=True)
