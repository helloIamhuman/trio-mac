"""Read-only Codex and Gemini pickers. No web listener, token access or model turns.

List only the signed-in user's interactive threads. Preview a selected thread with
summary items only. Never pass through file contents from tools or hidden events.
"""
import json, os, re, subprocess, sys, threading
from pathlib import Path

# Only fixed installation roots. A project-local executable is never used.
def executable(name,*preferred):
    roots=(Path.home()/'.local/bin', Path('/opt/homebrew/bin'), Path('/usr/local/bin'))
    options=tuple(Path(p) for p in preferred)+tuple(root/name for root in roots)
    return next((p for p in options if p.is_file() and os.access(p,os.X_OK)),options[0])
def providers():
    system=Path('/Applications')
    user=Path.home()/'Applications'
    codex='ChatGPT.app/Contents/Resources/codex-cli/bin/codex'
    dsh='DeepSeek Harness.app/Contents/Resources/runtime/cli/bin/dsh'
    return {'Codex':executable('codex',system/codex,user/codex),
            'Antigravity':executable('agy',Path.home()/'.codex/tools/antigravity-cli/agy'),
            'DeepSeek':executable('dsh',user/dsh,system/dsh)}
BIN=providers()
CLI=str(BIN['Codex'])
UUID = re.compile(r'[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}', re.I)
MODEL = re.compile(r'[A-Za-z0-9][A-Za-z0-9._:/-]{0,95}')
EFFORT = re.compile(r'[a-z][a-z0-9_]{0,23}')
SOURCE = ['appServer', 'vscode', 'cli']
AGY = BIN['Antigravity']
GEMINI = re.compile(r'gemini-(?!.*orchestrator)[a-z0-9][a-z0-9.-]{0,78}')
DEEPSEEK = ('deepseek-flash','deepseek-v4-pro')

def team_preferences(request):
    if request.get('mode') != 'Team':
        return '', DEEPSEEK[0]
    gemini=request.get('geminiModel','')
    deepseek=request.get('deepseekModel',DEEPSEEK[0])
    if not isinstance(gemini,str) or (gemini and not GEMINI.fullmatch(gemini)):
        raise ValueError('Choose a Gemini model in Collaboration.')
    if deepseek not in DEEPSEEK:
        raise ValueError('Choose Flash or V4 Pro for the DeepSeek inventory.')
    return gemini,deepseek

def gemini_models(output):
    # Only single-model Gemini entries are eligible. An orchestrator can
    # delegate on its own, outside the selected team roles and call cap.
    items=[]
    seen=set()
    for line in output.splitlines():
        pair=line.strip().split(None,1)
        if len(pair)!=2:continue
        slug,label=pair
        if not GEMINI.fullmatch(slug) or slug in seen:continue
        if not re.fullmatch(r'Gemini [A-Za-z0-9 ().+_-]{1,75}',label):continue
        items.append(dict(id=slug,label=label))
        seen.add(slug)
        if len(items)==80:break
    if not items:raise ValueError('No Gemini models returned. Check Antigravity sign-in and refresh.')
    return dict(models=items)

def gemini_index():
    try:
        env={k:v for k,v in os.environ.items() if k in ('HOME','USER','LOGNAME','LANG','LC_CTYPE','TMPDIR','SHELL')}
        env.update(NO_COLOR='1',PATH='/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin')
        result=subprocess.run([str(AGY),'models'],cwd='/',stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,timeout=18,check=True,env=env)
    except (OSError, subprocess.SubprocessError):
        raise ValueError('Gemini list unavailable. Check Antigravity sign-in and refresh.') from None
    return gemini_models(result.stdout.decode('utf-8',errors='replace'))

def preferences(req):
    model, effort = req.get('model') or '', req.get('effort') or ''
    if not isinstance(model,str) or (model and not MODEL.fullmatch(model)):
        raise ValueError('Choose a model from the Codex picker.')
    if not isinstance(effort,str) or (effort and not EFFORT.fullmatch(effort)):
        raise ValueError('Choose a reasoning level from the Codex picker.')
    return model,effort

def info(text, limit=120):
    return ' '.join(str(text or '').split())[:limit]

def model_index(rpc):
    records, cursor, seen = [], None, set()
    for _ in range(8):
        data=rpc('model/list',dict(limit=100,includeHidden=False,cursor=cursor))
        for row in data.get('data', []):
            key=row.get('model') or row.get('id') or ''
            if row.get('hidden') or not MODEL.fullmatch(key) or key in seen:continue
            seen.add(key)
            levels=[a.get('reasoningEffort','') for a in row.get('supportedReasoningEfforts', [])]
            records.append(dict(id=key,label=info(row.get('displayName') or key,64),
                levels=[s for s in levels if EFFORT.fullmatch(s)],effort=row.get('defaultReasoningEffort') or '',
                primary=bool(row.get('isDefault')),summary=info(row.get('description'),200),
                images='image' in (row.get('inputModalities') or [])))
        cursor=data.get('nextCursor')
        if not cursor:break
    if not records:raise ValueError('Codex returned an empty model list. Check the desktop sign-in.')
    conf={}
    try:conf=rpc('config/read',{'includeLayers':False}).get('config') or {}
    except (ValueError,RuntimeError):pass
    first=next((m for m in records if m['primary']),records[0])
    model=conf.get('model') if conf.get('model') in seen else first['id']
    item=next(m for m in records if m['id']==model)
    level=conf.get('model_reasoning_effort')
    return dict(models=records,defaultModel=model,defaultEffort=level if level in item['levels'] else item['effort'])

def title(row):
    if row.get('name'):return info(row['name'],160)
    raw=str(row.get('preview') or '')
    if raw.lstrip().startswith(('<environment_context>','<system','<developer','# AGENTS.md','<permissions ')):return 'Codex chat'
    return info(raw,110) or 'Codex chat'

def interactive(row):
    return (isinstance(row,dict) and UUID.fullmatch(row.get('id') or '') and row.get('modelProvider')=='openai'
        and row.get('source') in SOURCE and not row.get('ephemeral') and not row.get('parentThreadId')
        and row.get('originator')!='trio' and isinstance(row.get('cwd'),str) and row['cwd'].startswith('/'))

def brief(row):
    return dict(id=row['id'],title=title(row),root=row['cwd'],date=row.get('updatedAt') or 0,
                model=row.get('model') or '',effort=row.get('reasoningEffort') or '',
                project=bool(row.get('projectId')),active=(row.get('status') or {}).get('type')=='active')

def list_params():
    return dict(archived=False,currentAccountOnly=True,modelProviders=['openai'],sourceKinds=SOURCE,
                sortKey='updated_at',useStateDbOnly=True,limit=100)

def thread_index(rpc,request):
    cursor=request.get('cursor') or None
    if cursor is not None and (not isinstance(cursor,str) or len(cursor)>4096):raise ValueError('Refresh the chat list.')
    rows,seen=[],set()
    for _ in range(7):
        response=rpc('thread/list',dict(list_params(),cursor=cursor))
        for row in response.get('data',[]):
            if interactive(row) and row['id'] not in seen:
                rows.append(brief(row));seen.add(row['id'])
        cursor=response.get('nextCursor')
        if not cursor:break
    return dict(chats=rows,cursor=cursor or '')

def checked_row(rpc,session,root):
    if not isinstance(session,str) or not UUID.fullmatch(session) or not isinstance(root,str) or not os.path.isabs(root):
        raise ValueError('Select a saved Codex chat and project.')
    response=rpc('thread/list',dict(list_params(),includedThreadIds=[session],limit=1))
    row=next((r for r in response.get('data',[]) if interactive(r) and r['id']==session),None)
    if not row:raise ValueError('This conversation is unavailable for the signed-in account. Refresh Codex chats.')
    if os.path.realpath(row['cwd'])!=os.path.realpath(root):
        raise ValueError('The original project changed. Reopen the chat from Projects & chats.')
    return row

def turns_page(rpc,session,limit=12,cursor=None):
    return rpc('thread/turns/list',dict(threadId=session,limit=limit,cursor=cursor,sortDirection='desc',itemsView='summary'))

def blocked(row,turns):
    return ((row.get('status') or {}).get('type')=='active' or
            bool(turns and (turns[0].get('status') in ('inProgress','pending','queued') or
                (turns[0].get('status')=='interrupted' and not turns[0].get('completedAt')))))

def check_before_branch(rpc,session,root,latest):
    row=checked_row(rpc,session,root)
    turns=turns_page(rpc,session,1).get('data') or []
    if blocked(row,turns):raise ValueError('The latest turn may still be running in Codex. Open the original with Full Codex.')
    if not latest or not turns or turns[0].get('id')!=latest:
        raise ValueError('This chat changed in Codex. Reopen it from Projects & chats before sending.')

def item_message(item):
    if item.get('type')=='userMessage':
        user=True
        parts=[]
        for part in item.get('content') or []:
            if part.get('type')=='text':
                text=part.get('text','')
                if text.lstrip().startswith(('<environment_context>','<permissions instructions>','<developer_instructions>','# AGENTS.md instructions')):continue
                parts.append(text)
            elif part.get('type') in ('localImage','image'):parts.append('[Image]')
        text='\n'.join(parts)
    elif item.get('type')=='agentMessage' and item.get('phase') in (None,'final_answer','finalAnswer'):
        user=False;text=item.get('text','')
    else:return None
    if not text.strip():return None
    return dict(user=user,text=text if len(text)<=20000 else text[:20000]+'\n… Open Full Codex for the complete message.')

def transcript(rpc,request):
    session=request.get('id')
    row=checked_row(rpc,session,request.get('root'))
    page=turns_page(rpc,session,14)
    turns=page.get('data',[])
    messages=[]
    for turn in reversed(turns):
        for item in turn.get('items') or []:
            message=item_message(item)
            if message:messages.append(message)
    return dict(chat=brief(row),messages=messages,active=blocked(row,turns),more=bool(page.get('nextCursor')),
                latest=turns[0].get('id','') if turns else '')

def query(request,cli=CLI):
    if request.get('action')=='gemini':return gemini_index()
    proc=subprocess.Popen([cli,'app-server','--stdio'],cwd='/',text=True,encoding='utf-8',
        stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL)
    timer=threading.Timer(24,proc.kill);timer.start()
    counter=0
    def send(packet):
        proc.stdin.write(json.dumps(packet)+'\n');proc.stdin.flush()
    def rpc(method,params):
        nonlocal counter
        counter+=1
        send(dict(id=counter,method=method,params=params))
        for line in proc.stdout:
            resp=json.loads(line)
            if 'method' in resp or resp.get('id')!=counter:continue
            if 'result' in resp:return resp['result']
            raise RuntimeError('Unable to load the Codex library. Check sign-in and refresh.')
        raise RuntimeError('Codex did not respond. Refresh to retry.')
    try:
        rpc('initialize',dict(clientInfo=dict(name='trio',title='Trio',version='2.4')))
        send(dict(method='initialized',params={}))
        if request.get('action')=='models':return model_index(rpc)
        if request.get('action')=='threads':return thread_index(rpc,request)
        if request.get('action')=='read':return transcript(rpc,request)
        raise ValueError('Unknown library action.')
    finally:
        timer.cancel()
        try:proc.stdin.close()
        except OSError:pass
        try:proc.wait(timeout=1)
        except subprocess.TimeoutExpired:
            proc.terminate()
            try:proc.wait(timeout=1)
            except subprocess.TimeoutExpired:proc.kill();proc.wait()
        proc.stdout.close()
if __name__=='__main__':
    try:result=query(json.loads(sys.stdin.buffer.readline(16384)))
    except (RuntimeError,ValueError) as error:result={'error':str(error)[:180]}
    except Exception:result={'error':'Couldn’t open the installed Codex library. Refresh after checking the desktop sign-in.'}
    print(json.dumps(result,ensure_ascii=False,separators=(',',':')))
