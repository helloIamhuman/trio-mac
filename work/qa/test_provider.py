"""Protocol tests against local, synthetic processes only. No model calls."""
import sys, os, json, tempfile, threading, time, subprocess, signal, uuid
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path('work/src').resolve()))
import engine as e
import provider as p

SESSION='b0016382-c4ee-48ea-8fe3-be6997740764'
fake=r'''#!/usr/bin/env python3
import sys,os,json,time
SID='b0016382-c4ee-48ea-8fe3-be6997740764'
args=sys.argv[1:]
def emit(**data):print(json.dumps(data),flush=True)
def take():return json.loads(sys.stdin.readline())
def reply(req,res):emit(id=req['id'],result=res)
def notify(method,**data):emit(method=method,params=dict(threadId=SID,turnId='T',**data))
assert 'TEST_DO_NOT_PROPAGATE' not in os.environ
assert not any('dangerously' in x for x in args)
assert 'blueberry' not in ' '.join(args)
if '--stdio' in args:
    assert args==['app-server','--stdio']
    init=take();assert init['method']=='initialize'
    reply(init,{})
    assert take()['method']=='initialized'
    a=take()
    assert a['method'] in ('thread/start','thread/resume')
    params=a['params']
    aut=params['sandbox']=='workspace-write'
    if aut:
        assert params['approvalPolicy']=='on-request' and params['approvalsReviewer']=='auto_review'
    else:
        assert params['approvalPolicy']=='never' and params['sandbox']=='read-only'
    assert os.path.realpath(params['cwd'])==os.getcwd()
    if a['method']=='thread/resume':assert params['threadId']==SID
    else:assert params['ephemeral'] is False
    reply(a,dict(thread=dict(id=SID),cwd=os.getcwd(),model='sample-model',sandbox=dict(type='workspaceWrite' if aut else 'readOnly')))
    t=take()
    assert t['method']=='turn/start' and t['params']['threadId']==SID
    parts=t['params']['input']
    assert 'blueberry' in parts[0]['text'] and parts[1]['type']=='localImage'
    reply(t,dict(turn={'id':'T'}))
    emit(method='item/agentMessage/delta',params=dict(threadId='not-ours',itemId='X',delta='do-not-emit'))
    emit(method='item/agentMessage/delta',params=dict(threadId=SID,turnId='not-ours',itemId='X',delta='do-not-emit'))
    cmd=dict(id='C',type='commandExecution',command="/bin/zsh -lc 'wc -c private-file-argument'",aggregatedOutput='do-not-emit',status='inProgress')
    notify('item/started',item=cmd)
    notify('item/autoApprovalReview/started')
    notify('item/autoApprovalReview/completed',review=dict(status='approved',rationale='do-not-emit'))
    emit(id=80,method='item/commandExecution/requestApproval',params=dict(threadId=SID,turnId='T',command='printf OK',cwd=os.getcwd()))
    review=take()
    assert review['id']==80 and review['result']['decision']==('accept' if aut else 'decline')
    cmd.update(status='completed',exitCode=0)
    notify('item/completed',item=cmd)
    notify('item/agentMessage/delta',itemId='M',delta='Hello ')
    notify('item/agentMessage/delta',itemId='M',delta='there')
    notify('item/completed',item=dict(id='M',type='agentMessage',text='Hello there'))
    notify('turn/completed',turn=dict(id='T',status='completed'))
elif '--profile' in args:
    assert args[args.index('--permission-mode')+1]=='read-only'
    assert args[args.index('--approval-policy')+1]=='never'
    assert '--json' in args and args[-1]=='-'
    assert 'blueberry' in sys.stdin.read()
    if '--session-id' in args:assert args[args.index('--session-id')+1]=='session-'+SID
    emit(type='session',sessionId='session-'+SID)
    emit(type='thinking',text='do-not-emit')
    emit(type='tool_call',callId='DD',tool='ls',input='do-not-emit')
    emit(type='tool_result',callId='DD',status='ok',result='do-not-emit')
    emit(type='text',text='Hello there')
    emit(type='final',sessionId='session-'+SID,reason={'kind':'completed'},text='Hello there')
else:
    assert '--sandbox' in args and '--input-format' in args and '--output-format' in args
    assert args[args.index('--mode')+1] in ('auto','plan')
    if '--conversation' in args:assert args[args.index('--conversation')+1]==SID
    user=take()
    assert user['event']=='user' and 'blueberry' in user['message']['content']
    if 'slow-fake' in user['message']['content']:time.sleep(30)
    emit(event='init',conversation_id=SID)
    emit(event='step_update',step_update=dict(step_type='tool',tool_name='read_file',tool_info={'output':'do-not-emit'},state='DONE'))
    emit(event='step_update',step_update=dict(step_type='agent_response',step_index=1,state='DONE',text_delta='Hello there',thinking='do-not-emit'))
    emit(event='result',result=dict(status='SUCCESS',conversation_id=SID,response='Hello there'))
'''
def assertion_error(f,exception=ValueError):
    try:f()
    except exception: return
    raise AssertionError('expected rejection')
with tempfile.TemporaryDirectory() as tmp:
    root=Path(tmp).resolve()
    exe=root/'provider'
    exe.write_text(fake);exe.chmod(0o700)
    binaries={name:exe for name in (p.CODEX,p.AGY,p.DSH)}
    image=root/'shape.png'
    image.write_bytes(b'unit test')
    records=[]
    def capture(*entry):records.append(entry)
    def job(who=p.CODEX,write=True,session=None,prompt='blueberry'):
        req=dict(mode=who,edit=write,prompt=prompt,session=session)
        if who==p.CODEX:req['attachments']=[dict(kind='image',path=str(image))]
        return p.Direct(req,root,binaries,e.documents,threading.Event(),capture)
    for who in (p.CODEX,p.AGY,p.DSH):
        for write,session in [(True,None),(False,SESSION)]:
            records.clear()
            j=job(who,write,session)
            if who==p.DSH:assert not j.write
            with patch.dict(os.environ,{'TEST_DO_NOT_PROPAGATE':'do-not-emit'}),patch.object(j,'gate',return_value='accept') as gate:
                j.run()
                assert gate.call_count==int(who==p.CODEX and write)
            assert j.finished and j.session==SESSION and j.p.returncode==0
            assert records[-1]==(who,'Reply','reply','Hello there')
            assert ''.join(x[3] for x in records if x[2]=='delta')=='Hello there'
            assert 'do-not-emit' not in str(records) and 'private-file-argument' not in str(records)
            assert sum(x[2]=='session' for x in records)==int(session is None)
            assert any(x[2]=='activity' for x in records)
    print('Passed streaming, session resume, action summaries, process isolation and read-only gates for all three providers.')
    assert '--approve-for-me' in e.cmd(e.C,True) and 'read-only' in e.cmd(e.C,False)
    assert all('read-only' in e.cmd(e.D,flag) for flag in (True,False))
    overlay=Path('work/src/account.yml').read_text()
    for tag in ('credentials','authorization','deepseek-account'):
        assert '- id: '+tag+'\n  disabled: false' in overlay
    assert not any(x in overlay.lower() for x in ('api_key','password','token:','secret:'))
    assertion_error(lambda:job(session='../invalid'))
    assertion_error(lambda:job('Other'))
    j=job(session=SESSION)
    assertion_error(lambda:j.reference(str(uuid.uuid4())))
    assertion_error(lambda:j.server_request('item/commandExecution/requestApproval',dict(threadId='unrelated')),RuntimeError)
    for message in ['rate limit private','sign_in_required private','failed to resume private','error private']:
        assert 'private' not in p.safe_error(message,p.DSH)
    for detail in ['','foo\x00','request\u202E','password=private','Bearer secret','z'*12001]:
        assert j.gate('Test',detail)==''
    result=j.server_request('item/commandExecution/requestApproval',{})
    assert result=={'decision':'decline'}
    f={'id':'f','type':'fileChange','changes':[{'path':'notes.txt','diff':'+abc','kind':{'type':'add'}}]}
    j.codex_event(dict(method='item/started',params=dict(threadId=SESSION,item=f)))
    with patch.object(j,'gate',return_value='accept') as g:
        assert j.server_request('item/fileChange/requestApproval',{'itemId':'f'})=={'decision':'accept'}
        assert '+abc' in g.call_args.args[1] and 'notes.txt' in g.call_args.args[1]
        assert j.server_request('item/permissions/requestApproval',{'permissions':{'network':{'enabled':True}}})['scope']=='turn'
        assert j.server_request('item/tool/requestUserInput',{'questions':[{'isSecret':True}]})=={'answers':{}}
    assert j.server_request('mcpServer/elicitation/request',{})['action']=='decline'
    for scenario in ['allow','wrong-id','end','cancel']:
        j=job()
        read,write=os.pipe()
        with os.fdopen(read,'rb') as reader,os.fdopen(write,'wb',0) as writer,patch.object(sys,'stdin',reader):
            def respond(who,step,kind,value):
                if kind=='gate':
                    if scenario=='end':writer.close()
                    elif scenario=='cancel':j.stop.set()
                    else:
                        ident=json.loads(value)['id'] if scenario=='allow' else 'wrong'
                        msg=(json.dumps(dict(id=ident,answer='accept'))+'\n').encode()
                        writer.write(msg[:5]);writer.write(msg[5:])
                capture(who,step,kind,value)
            j.send=respond
            if scenario=='cancel':assertion_error(lambda:j.gate('Test','printf ok'),InterruptedError)
            else:assert j.gate('Test','printf ok')==('accept' if scenario=='allow' else '')
            assert records[-1][2]=='gateClosed'
    j=job(p.AGY,prompt='blueberry slow-fake')
    timer=threading.Timer(.25,j.stop.set)
    timer.start()
    t=time.monotonic()
    assertion_error(j.run,InterruptedError)
    assert time.monotonic()-t<4 and j.p.poll() is not None
    timer.join()
    print('Passed consent routing, previews, credential filtering, mismatched sessions, EOF, cancellation and worker cleanup.')
