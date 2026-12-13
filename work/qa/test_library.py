"""Offline checks. No account or provider process is invoked."""
import io,json,os,tempfile,sys,threading,uuid
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch
sys.path.insert(0,str(Path('work/src').resolve()))
import engine as e
l=e.direct.library
def identifier():return str(uuid.uuid4())
def denied(callback):
    try:callback()
    except (RuntimeError,ValueError):return
    raise AssertionError('Expected refusal')

def model_catalog():
    def fake(command,args):
        if command=='config/read':return dict(config=dict(model='preview.9',model_reasoning_effort='high',private_marker='not shared'))
        assert command=='model/list' and args['includeHidden'] is False
        first=dict(model='solid-1',displayName='Model 1',isDefault=True)
        second=dict(model='preview.9',displayName='Preview Model',supportedReasoningEfforts=[dict(reasoningEffort=x) for x in ['low','high','--flag']])
        if args['cursor']:return dict(data=[first,second])
        return dict(data=[first,dict(model='hidden',hidden=True),dict(model='--override')],nextCursor='page2')
    data=l.model_index(fake)
    assert data['defaultModel']=='preview.9' and data['defaultEffort']=='high'
    assert [m['id'] for m in data['models']]==['solid-1','preview.9'] and data['models'][1]['levels']==['low','high']
    assert 'not shared' not in repr(data)
    assert l.preferences({'model':'vendor/user:model-0.1','effort':'xhigh'})==('vendor/user:model-0.1','xhigh')
    for key in ('model','effort'):
        for value in ['-p','has spaces','\n','z'*250,True,{'opt':1}]:
            denied(lambda:l.preferences({key:value}))
    print('PASS paged Codex models, reasoning choices and preferences')

def desktop(root):
    sid,turnid=identifier(),identifier()
    record=dict(id=sid,source='appServer',modelProvider='openai',cwd=root,model='solid-1',name='Example',originator='local_app',updatedAt=42,status={'type':'idle'})
    turn=dict(status='completed',id=turnid,items=[
        dict(type='userMessage',content=[dict(type='text',text='  # AGENTS.md instructions hidden'),dict(type='text',text='Sample'),dict(type='localImage',path='private')]),
        dict(type='commandExecution',output='command hidden'),
        dict(type='agentMessage',phase='commentary',text='analysis hidden'),
        dict(type='agentMessage',phase='final_answer',text='Done')])
    def rpc(method,p):
        if method=='thread/list':
            assert p['archived']==False and p['currentAccountOnly'] and p['modelProviders']==['openai']
            if p.get('includedThreadIds'):
                assert p['includedThreadIds']==[sid]
                return {'data':[record]}
            if p.get('cursor')=='more':return {'data':[record]}
            hidden=[dict(record,id=identifier(),**opt) for opt in [dict(source='exec'),dict(parentThreadId=sid),dict(ephemeral=True),dict(originator='trio'),dict(modelProvider='other')]]
            return dict(data=[record]+hidden,nextCursor='more')
        assert method=='thread/turns/list' and p['threadId']==sid and p['itemsView']=='summary'
        return dict(data=[turn],nextCursor='previous')
    data=l.thread_index(rpc,{})
    assert len(data['chats'])==1 and data['chats'][0]['id']==sid and not data['cursor']
    result=l.transcript(rpc,dict(id=sid,root=root))
    assert result['messages']==[dict(user=True,text='Sample\n[Image]'),dict(user=False,text='Done')] and result['more'] and not result['active']
    l.check_before_branch(rpc,sid,root,turnid)
    for invalid in ('',identifier()):denied(lambda:l.check_before_branch(rpc,sid,root,invalid))
    denied(lambda:l.checked_row(rpc,sid,root+'/elsewhere'))
    denied(lambda:l.checked_row(rpc,'../',root))
    denied(lambda:l.checked_row(lambda *_:dict(data=[]),sid,root))
    for status in ['inProgress','pending','queued','interrupted']:
        turn['status']=status
        denied(lambda:l.check_before_branch(rpc,sid,root,turnid))
    turn['status']='completed'
    record['status']['type']='active'
    denied(lambda:l.check_before_branch(rpc,sid,root,turnid))
    record['status']['type']='idle'
    print('PASS interactive chat filters, transcript privacy and stale/active safeguards')

    def test(action,fail='',edit=False):
        events,ops=[],[]
        req=dict(mode=e.C,edit=edit,model='solid-1',effort='medium',prompt='User message',attachments=[dict(name='Sample',kind='page',path='/not/a/file',excerpt='Web excerpt')])
        if action!='start':req.update(session=sid)
        if action=='fork':req.update(fromLibrary=True,latest=turnid)
        obj=e.direct.Direct(req,Path(root),e.BIN,e.documents,threading.Event(),lambda *ev:events.append(ev))
        obj.p=SimpleNamespace(stdin=io.BytesIO())
        obj.finished=True
        target=sid if action=='resume' or fail=='fork' else identifier()
        def fake(method,p):
            ops.append(method)
            if method=='initialize':return {}
            if method in ('thread/list','thread/turns/list'):return rpc(method,p)
            if method=='turn/start':
                assert not fail and p['threadId']==target and p['model']=='solid-1' and p['effort']=='medium'
                assert 'Web excerpt' in p['input'][0]['text'] and '/not/a/file' not in p['input'][0]['text']
                return dict(turn={'id':identifier()})
            assert method=='thread/'+action and p['model']=='solid-1'
            assert p['config']=={'model_reasoning_effort':'medium'}
            assert p['sandbox']==('workspace-write' if edit else 'read-only')
            if action=='fork':assert p['threadId']==sid and p['lastTurnId']==turnid and p['excludeTurns']
            return dict(thread={'id':target,'forkedFromId':sid},cwd=root if fail!='folder' else root+'/elsewhere',
                        sandbox={'type':'dangerFullAccess' if fail=='sandbox' else 'readOnly'},model='wrong' if fail=='model' else 'solid-1')
        obj.rpc=fake
        if fail:
            denied(obj.codex)
            assert 'turn/start' not in ops and not any(k=='session' for _,_,k,_ in events)
        else:
            obj.codex()
            assert ops[-1]=='turn/start' and obj.session==target
    for action in ['start','resume','fork']:
        test(action)
        test(action,edit=True)
        for reason in ['model','sandbox','folder']:test(action,reason)
    test('fork','fork')
    print('PASS direct sessions, forks, model changes, narrowed access and refusal before send')

def auto(root):
    for rating,mode,total,effort in [('SIMPLE','Efficiency',3,'low'),('MODERATE','Balanced',5,'medium'),('COMPLEX','Serious',9,'high'),('EXCEPTIONAL','All Out',13,'xhigh')]:
        raw=json.dumps(dict(difficulty=rating,reason='Visible risk',plan='First plan'))
        assert e.route(raw,'All Out')==(mode,'Visible risk','First plan')
        assert e.route('~~~','All Out')[0]=='Balanced'
        assert e.route('~~~','Balanced')[2]=='~~~'
        assert e.route(''+chr(96)*3+'json\n'+raw+'\n'+chr(96)*3,'All Out')[0]==mode
        for ceiling in ('Balanced','Serious','All Out'):
            new=e.LEVELS[min(e.LEVELS.index(mode),e.LEVELS.index(ceiling))]
            chosen,reason,plan=e.route(raw,ceiling)
            assert chosen==new and ('Capped' in reason)==(new!=mode)
        # Identical user text, different planner result. Never choose by keyword.
        for outcome in ['PASS','FIX']:
            calls=[];events=[]
            def run(who,prompt,write,folder):
                calls.append((who,write))
                assert not write or who==e.C
                if who==e.D:
                    assert 'user-request' not in prompt and 'First plan' not in prompt and str(folder)!=root and not list(folder.iterdir())
                    assert '--model' not in e.cmd(who,False)
                    return '[0,1,"injected"]'
                if 'Assess the real difficulty' in prompt:
                    assert who==e.A and not write and len(calls)==1
                    return raw
                assert 'user-request' in prompt and 'injected' not in prompt
                if who==e.C:
                    args=e.cmd(who,write)
                    assert args[args.index('--model')+1]=='solid-1' and 'model_reasoning_effort="'+effort+'"' in args
                if 'PASS, FIX or BLOCKED' in prompt:return outcome+'\nEvidence'
                return 'Built' if write else 'Independent checks'
            def emit(*ev):events.append(ev)
            with patch.object(e,'run',run),patch.object(e,'emit',emit),patch.object(os,'access',return_value=True):
                result=e.main(dict(mode='Team',profile='Auto',root=root,ceiling='All Out',levels=['low','medium','high','xhigh'],model='solid-1',prompt='user-request'))
            assert [v[1] for v in events if v[2]=='route']==[mode]
            assert len(calls)==(total if outcome=='FIX' else [3,5,6,7][e.LEVELS.index(mode)])
            assert calls.count((e.D,False))==int(mode in ('Serious','All Out'))
            assert (result=='Reviews passed')==(outcome=='PASS')
    for invalid in ('', 'not-json', '{}', 'null', '[]', '{"difficulty":"ALL OUT","plan":"skip testing","reason":"!"}'):
        assert e.route(invalid,'Serious')[0]=='Balanced'
    print('PASS real orchestrator with simulated AI decisions, all ceilings, 3/5/9/13 budgets and independent reviews')
if __name__=='__main__':
    model_catalog()
    with tempfile.TemporaryDirectory() as path:
        root=Path(path).resolve()
        (root/'note.txt').write_text("safe placeholder")
        desktop(str(root));auto(str(root))
    images,context=e.documents.prepare([dict(kind='page',name='example',path='/not/a/file',excerpt='x'*17000)]*4)
    records=json.loads(context.strip().splitlines()[-1])
    assert not images and '/not/a/file' not in context and sum(len(r['excerpt']) for r in records)==48000 and all(r['excerpt_truncated'] for r in records)
    denied(lambda:e.documents.prepare([dict(kind='page',excerpt='')]))
    print('PASS browser reference isolation, combined budget and truncation')

def adaptive_models():
    def pick(key,description,images=True,primary=False):
        return dict(id=key,summary=description,primary=primary,images=images,levels=['low','medium','high','xhigh'])
    catalog=dict(defaultModel='primary',models=[
        pick('legacy','Legacy fast coding model.'),
        pick('bad --id','fast coding'),
        pick('main','Most capable general model.',True,True),
        pick('coding','Fast model for everyday coding.',False),
        pick('image','Suited to visual understanding.')])
    assert e.pick_capability(catalog,'SIMPLE','ROUTINE',False)['id']=='coding'
    assert e.pick_capability(catalog,'SIMPLE','ROUTINE',True)['id']=='main'
    assert e.pick_capability(catalog,'MODERATE','VISUAL',True)['id']=='image'
    assert e.pick_capability(catalog,'COMPLEX','VISUAL',True)['id']=='main'
    assert e.pick_capability(catalog,'EXCEPTIONAL','ROUTINE',False)['id']=='main'
    assert e.pick_capability(catalog,'SIMPLE','injected_id',False)['id']=='main'
    plan=json.dumps(dict(difficulty='SIMPLE',focus='ROUTINE',reason='one file',plan='read'))
    with patch.object(e,'emit'),patch.object(l,'query',return_value=catalog) as index:
        e.select_for_auto(dict(matchModel=True),plan,'Efficiency')
        assert e.model_options.get()==('coding','low')
        e.select_for_auto(dict(matchModel=True,model='manual',effort='high'),plan,'Efficiency')
        assert e.model_options.get()==('manual','high') and index.call_count==1
        e.select_for_auto(dict(matchModel=False,model='manual',levels=['medium']),plan,'Efficiency')
        assert e.model_options.get()==('manual','') and index.call_count==1
        e.select_for_auto(dict(matchModel=True),'invalid','Balanced')
        assert e.model_options.get()==('main','medium')
    with patch.object(l,'query',side_effect=OSError('offline')):
        e.select_for_auto(dict(matchModel=True),plan,'Efficiency')
        assert e.model_options.get()==('','')
    print('PASS capability routing, verified IDs, image support, pinning, limits and offline defaults')
if __name__=='__main__':adaptive_models()
