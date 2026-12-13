function test_crossing_order_policy()
%TEST_CROSSING_ORDER_POLICY The opt-in output-row display convention.
% A port block's Y order is a drawing choice: translating it keeps its Port
% number and its wire. The four-channel reversal recorded in the reference
% crossing experiment is the minimal case. This locks in that the normal chain
% writer still refuses the conflict, the convention is explicit only, and the
% live writeback is the same drawing with one exact undo.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
work=tempname; [ok,msg,id]=mkdir(work); assert(ok&&isempty(id),'%s',msg);
cleanWork=onCleanup(@() rmdir(work,'s')); %#ok<NASGU>
[~,uid]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_cross_' uid(end-11:end)]);
file=fullfile(work,[mdl '.slx']); makeBank(mdl,file);
h=load_system(file); cleanModel=onCleanup(@() close_system(h,0)); %#ok<NASGU>
s=[mdl '/Bank'];
% Handles from the building session died with that session's close; resolve
% them by path on the loaded copy instead of trusting stale numbers.
b=zeros(4,2);
for k=1:4
    b(k,1)=getSimulinkBlockHandle([s '/in' num2str(k)]);
    b(k,2)=getSimulinkBlockHandle([s '/out' num2str(k)]);
end
assert(all(b(:)>0),'The bank fixture did not load completely.');
tgt=s;   % previewLayout arranges the layer it is given, not its parent model.
% 1. The numbering-first chain writer still refuses a conflict between sides.
[ok,why]=simunanju.layout.portChainOrder(s,struct('Probe',true));
assert(~ok&&contains(why,'output port orders conflict'),'Unexpected strict preflight: %s',why);
% 2. The opt-in convention accepts the same layer, read-only.
[ok,why]=simunanju.layout.portChainOrder(s,struct('Probe',true,'BySignal',true));
assert(ok,'By-signal preflight refused a straight reversal: %s',why);
ports0=cell2mat(vals(b(:,2),'Port')); [sem0,geo0]=simunanju.layout.diagramSignature(s);
lines0=sort(find_system(s,'SearchDepth',1,'FindAll','on','Type','line'));
before=simunanju.metrics.layoutMetrics(s);
assert(before.numCrossings>0,'The fixture must begin with crossings; got %d.',before.numCrossings);
assert(before.portBlockChecks.numIncorrectYOrder==0,'The fixture must begin with both port rows numbered top-down.');
% 3. It is a convention, not a default: never mixed, never a refine move, never
%    applied to a region that does not contain the whole layer.
mustError(@() simunanju.previewLayout(tgt,'Strategies',["port-chains-by-signal" "align-ports"], ...
    'OutputDir',work,'OpenPreview',false,'ForceReevaluate',true),'simunanju:preview:Strategy');
mustError(@() simunanju.previewLayout(tgt,'Mode','refine','Strategies',"port-chains-by-signal", ...
    'OutputDir',work,'OpenPreview',false,'ForceReevaluate',true),'simunanju:preview:Mode');
rsel=simunanju.previewLayout(tgt,'Selection',{[tgt '/in1']}, ...
    'Strategies',"port-chains-by-signal",'OutputDir',work,'OpenPreview',false,'ForceReevaluate',true);
assert(~rsel.accepted&&~isempty(rsel.trials)&&contains(rsel.trials(1).reason,'完整图层'), ...
    'A region must not trigger the whole-layer row writer: %s',rsel.reason);
assert(isequaln(sem0,simunanju.layout.diagramSignature(s)),'A refused experiment edited the source.');
% 4. Through the public entry point, on a saved source, with a stability sweep.
r=simunanju.previewLayout(tgt,'Strategies',"port-chains-by-signal",'OutputDir',work, ...
    'OpenPreview',false,'ForceReevaluate',true);
assert(r.accepted,'%s | %s',r.reason,trialText(r));
q=r.metrics;
assert(q.numCrossings==0&&q.numBends==0&&q.numLinesCrossingBlocks==0&&q.numNonOrthogonalSegments==0, ...
    'The signal-ordered rows must be straight: %s',r.reason);
assert(q.portBlockChecks.numInputYInversions==0&&q.portBlockChecks.numOutputYInversions==6, ...
    'Input rows stay numbered top-down and all six output pairs must be reported inverted.');
assert(q.portBlockChecks.numIncorrectYOrder==q.portBlockChecks.numOutputYInversions, ...
    'The only reported order errors must be the output rows the user asked for.');
% 5. The live writeback must reproduce that drawing with ports and wires intact.
ctx=simunanju.Context(s); st=ctx.undoStack();
reg=simunanju.undo.ActionStack.registry(); cleanHistory=onCleanup(@() remove(reg,s)); %#ok<NASGU>
disk=readBytes(file); ap=simunanju.applyLayoutInPlace(r,ctx);
assert(ap.undo,'%s',ap.reason);
m=simunanju.metrics.layoutMetrics(s);
assert(sameMetrics(m,q),'Live writeback differs from the verified preview.');
assert(isequaln(sem0,simunanju.layout.diagramSignature(s)),'Connections, ports or signal metadata changed.');
assert(isequal(cell2mat(vals(b(:,2),'Port')),ports0),'An output Port number was renumbered.');
assert(isequal(lines0,sort(find_system(s,'SearchDepth',1,'FindAll','on','Type','line'))),'A wire object was replaced.');
% 6. Every channel is one horizontal run in input-Port order, and the output
%    block that owns it sits on that row.
prevY=-inf; rows=zeros(1,4);
for k=1:4
    l=outLine(b(k,1)); p=double(get_param(l,'Points'));
    assert(size(p,1)==2&&p(1,2)==p(2,2)&&p(2,1)>p(1,1),'Channel %d is not one horizontal run.',k);
    assert(p(1,2)>prevY,'The input rows must stay in Port order top-down.'); prevY=p(1,2); rows(k)=p(1,2);
    d=get_param(l,'DstPortHandle'); assert(numel(d)==1&&d>0);
    dp=double(get_param(d,'Position'));
    assert(dp(2)==p(1,2),'The output pin is not on its wire row.');
    assert(strcmp(get_param(get_param(d,'Parent'),'Port'),num2str(5-k)), ...
        'The wire must still end on the port block with Port %d.',5-k);
end
assert(numel(unique(rows))==4,'Channels must not share a row.');
assert(strcmp(get_param(h,'Dirty'),'on')&&isequal(readBytes(file),disk),'Writeback must not save the model.');
% 7. One undo restores the original drawing, numbers and the file on disk.
st.undo();
[su,gu]=simunanju.layout.diagramSignature(s);
assert(isequaln(su,sem0)&&isequaln(gu,geo0),'Undo did not restore the original geometry.');
assert(isequal(cell2mat(vals(b(:,2),'Port')),ports0));
assert(isequal(lines0,sort(find_system(s,'SearchDepth',1,'FindAll','on','Type','line'))));
assert(isequal(readBytes(file),disk));
fprintf('PASS crossing policy: %d -> 0 crossings, %d output rows follow wires, Port numbers and wires unchanged, one exact undo.\n', ...
    before.numCrossings,q.portBlockChecks.numOutputYInversions);
end

function makeBank(mdl,file)
h=new_system(mdl,'Model','ErrorIfShadowed'); clean=onCleanup(@() close_system(h,0)); %#ok<NASGU>
s=[mdl '/Bank']; add_block('built-in/SubSystem',s); b=zeros(4,2);
for k=1:4
    y=30+70*(k-1);
    b(k,1)=add_block('built-in/Inport',[s '/in' num2str(k)],'Port',num2str(k),'Position',[30 y 60 y+14]);
    b(k,2)=add_block('built-in/Outport',[s '/out' num2str(k)],'Port',num2str(k),'Position',[420 y 450 y+14]);
end
% Deterministic Z routes, each dropping in its own channel: the reversal then
% really crosses. Simulink's smart router may instead detour around the whole
% bank, which hides the defect from a segment-intersection count.
for k=1:4
    l=connect(s,b(k,1),b(5-k,2));
    sp=double(get_param(get_param(b(k,1),'PortHandles').Outport,'Position'));
    dp=double(get_param(get_param(b(5-k,2),'PortHandles').Inport,'Position'));
    x=90+40*(k-1);
    set_param(l,'Points',[sp; x sp(2); x dp(2); dp]);
end
save_system(h,file);
end

function l=connect(s,a,z)
pa=get_param(a,'PortHandles'); pz=get_param(z,'PortHandles');
l=add_line(s,pa.Outport,pz.Inport,'autorouting','on');
end

function l=outLine(b)
p=get_param(b,'PortHandles'); l=get_param(p.Outport,'Line');
end

function v=vals(h,key)
v=cell(0,1); if isempty(h), return; end
v=get_param(h(:),key); if ~iscell(v), v={v}; end; v=v(:);
end

function t=trialText(r)
t=strjoin(arrayfun(@(x)[x.strategy ': ' x.reason],r.trials,'UniformOutput',false),'; ');
end

function mustError(f,id)
try
    f();
catch err
    assert(strcmp(err.identifier,id),'Expected %s; got %s: %s',id,err.identifier,err.message); return
end
error('simunanju:test:UnexpectedSuccess','Expected %s but the call succeeded.',id);
end

function tf=sameMetrics(a,b)
n={'numBlockOverlaps','numLinesCrossingBlocks','numNonOrthogonalSegments','numCrossings','numBends', ...
    'numSignalLines','numBranchPoints','layoutArea','totalLineLength'};
tf=all(isfield(a,n))&&all(isfield(b,n));
for k=1:numel(n)
    x=a.(n{k}); y=b.(n{k}); tf=tf&&abs(x-y)<=32*eps(max([abs(x) abs(y) 1]));
end
end

function c=readBytes(f)
h=fopen(f,'rb'); assert(h>=0); clean=onCleanup(@() fclose(h)); %#ok<NASGU>
c=fread(h,Inf,'*uint8');
end
