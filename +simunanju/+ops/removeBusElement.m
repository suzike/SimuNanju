function report=removeBusElement(ctx,lineHandle,elementName)
%REMOVEBUSELEMENT Remove one element from a bus signal and its downstream uses.
% Traces the bus line to its Bus Creator, removes the element input, shrinks
% the creator, and updates the Bus Selectors actually fed by THAT bus. A
% selector on an unrelated bus that happens to use the same leaf name is left
% alone; when a selector naming the element cannot be proven to belong to
% another bus, the action refuses before writing instead of corrupting it.
% Reconnect only the affected suffix of the creator and each selector.
% A global model snapshot would also replay unrelated diagrams on undo.
arguments
    ctx
    lineHandle (1,1) double
    elementName (1,1) string
end
report=struct('element',elementName,'removedLines',0,'updatedSelectors',0, ...
    'untouchedSelectors',strings(0,1),'dryRun',ctx.DryRun);
if ctx.DryRun, return; end
if ~isreal(lineHandle)||lineHandle<=0||~ishandle(lineHandle)|| ...
        ~strcmp(get_param(lineHandle,'Type'),'line')||~strcmp(get_param(lineHandle,'Parent'),ctx.SystemPath)
    error('simunanju:bus:InvalidLine','Select a live bus line in the current system.');
end
if ismissing(elementName)||strlength(strtrim(elementName))==0||contains(elementName,",")
    error('simunanju:bus:InvalidElement','Select one nonempty bus element name.');
end
if contains(elementName,".")
    error('simunanju:bus:NestedBus','Nested bus element paths cannot be removed safely.');
end
sp=get_param(lineRoot(lineHandle),'SrcPortHandle');
if ~isscalar(sp)||sp<=0
    error('simunanju:bus:NoSource','The bus line has no source port.');
end
srcBlock=get_param(sp,'Parent');
creatorH=get_param(srcBlock,'Handle');
[plan,strangers]=preflight(creatorH,elementName);
before=capture(plan);
after=before;
for k=1:numel(after)
    after(k).value=plan(k).value;
    after(k).wires(1)=[];
end
% R2023b removes the LAST input when Inputs shrinks, not the selected one.
% Reconnect the surviving suffix in order, then record the actual routed points.
installed=transition(plan,before,after,false);
try
    ctx.push("删除总线元素", @()transition(plan,installed,before,true), ...
        @()redoBusElement(plan,before,installed,elementName));
catch ME
    transition(plan,installed,before,true);
    rethrow(ME);
end
report.removedLines=nnz(arrayfun(@(b)b.wires(1).peer>0,before));
report.updatedSelectors=numel(plan)-1;
report.untouchedSelectors=reshape(strangers,1,[]);
end

function [plan,strangers]=preflight(creatorH,elementName)
% Undo recreates lines. Keep their current handles separate from the port
% identities so redo can prove it would still remove exactly the same uses.
if ~ishandle(creatorH)||~strcmp(get_param(creatorH,'BlockType'),'BusCreator')
    error('simunanju:bus:NotCreator','The bus line source is not a Bus Creator.');
end
srcBlock=getfullname(creatorH);
cph=get_param(creatorH,'PortHandles');
nInputs=numel(cph.Inport);
if nInputs<2||str2double(get_param(creatorH,'Inputs'))~=nInputs
    error('simunanju:bus:InvalidCreator','The Bus Creator must have at least two numbered inputs.');
end
inputNames=strings(nInputs,1);
roots=zeros(nInputs,1);
for k=1:nInputs
    l=get_param(cph.Inport(k),'Line');
    if l<=0
        error('simunanju:bus:InvalidInput','Bus Creator input %d is disconnected.',k);
    end
    roots(k)=lineRoot(l);
    sp=get_param(roots(k),'SrcPortHandle');
    if ~isscalar(sp)||sp<=0
        error('simunanju:bus:InvalidInput','Bus Creator input %d has no source.',k);
    end
    inputNames(k)=string(get_param(roots(k),'Name'));
    if contains(inputNames(k),".")||strcmp(get_param(get_param(sp,'Parent'),'BlockType'),'BusCreator')
        error('simunanju:bus:NestedBus','Bus Creator input %d is a nested bus.',k);
    end
    if strlength(inputNames(k))==0, inputNames(k)="element"+string(k); end
end
idx=find(inputNames==elementName);
if isempty(idx)
    error('simunanju:bus:ElementNotFound','Element "%s" not found in the bus.',elementName);
end
if ~isscalar(idx)
    error('simunanju:bus:AmbiguousElement','Multiple Bus Creator inputs match "%s".',elementName);
end
if numel(unique(inputNames))~=nInputs
    error('simunanju:bus:AmbiguousElement','Bus Creator inputs must be uniquely named.');
end
for k=idx+1:nInputs
    if isempty(get_param(roots(k),'Name'))
        error('simunanju:bus:ImplicitName','Reindexing an unnamed input would change its implicit name.');
    end
end
plan=struct('block',creatorH,'side','Inport','first',idx,'param','Inputs','value',num2str(nInputs-1));
% Prove every selector that names the element is on THIS bus or clearly on
% another one, before any mutation.
fed=fedSelectors(creatorH);
named=namedSelectors(bdroot(srcBlock),elementName);
strangers=setdiff(named,fed);
for k=reshape(strangers,1,[])
    src=busSource(k);
    if isempty(src)||strcmp(getfullname(src),srcBlock)
        error('simunanju:bus:UnresolvedSelector','Cannot prove that %s reads a different bus.',k);
    end
end
for bs=reshape(fed,1,[])
    sigs=strtrim(split(string(get_param(bs,'OutputSignals')),","));
    if any(contains(sigs,"."))
        error('simunanju:bus:NestedBus','Nested selections on %s cannot be updated safely.',bs);
    end
    ei=find(sigs==elementName);
    if isempty(ei), continue; end
    ph=get_param(bs,'PortHandles');
    if ~isscalar(ei)||numel(sigs)<2||numel(ph.Outport)~=numel(sigs)||any(strlength(sigs)==0)
        error('simunanju:bus:InvalidSelector','%s needs distinct output ports and at least one remaining signal.',bs);
    end
    sigs(ei)=[];
    plan(end+1)=struct('block',get_param(bs,'Handle'),'side','Outport','first',ei, ...
        'param','OutputSignals','value',char(strjoin(sigs,","))); %#ok<AGROW>
end
end

function dp=singleDestination(root,sharedError)
% A trunk can report descendant pins as well as having child segments.
dp=get_param(root,'DstPortHandle');
if any(get_param(root,'LineChildren')>0)||numel(dp)>1
    error(sharedError,'Cannot delete a branched signal without affecting other consumers.');
end
if ~isscalar(dp)||dp<=0||~strcmp(get_param(dp,'PortType'),'inport')
    error('simunanju:bus:InvalidLine','The signal must terminate at one input port.');
end
end

function state=capture(plan)
% Store the stable end of each connection. The local port handle can change
% when the creator/selector is resized, so its identity is its suffix index.
state=struct('value',{},'wires',{});
for k=1:numel(plan)
    b=plan(k); pins=suffix(b); inputs=strcmp(b.side,'Inport');
    wires=repmat(struct('peer',-1,'points',[],'line',struct(),'port',struct()),1,numel(pins));
    for j=1:numel(pins)
        l=get_param(pins(j),'Line');
        if l<=0
            if inputs, error('simunanju:bus:InvalidInput','Missing creator input.'); end
            continue
        end
        root=lineRoot(l); src=get_param(root,'SrcPortHandle');
        if inputs
            singleDestination(root,'simunanju:bus:SharedInput'); peer=src;
        else
            peer=singleDestination(root,'simunanju:bus:SharedOutput');
        end
        if ~isscalar(peer)||peer<=0||ismember(get_param(get_param(peer,'Parent'),'Handle'),[plan.block])
            error('simunanju:bus:InvalidLine','Cannot resolve an independent endpoint.');
        end
        if ~isempty(get_param(root,'RequirementInfo'))
            error('simunanju:bus:LinkedSignal','Cannot recreate a signal with requirement links.');
        end
        wires(j).peer=peer;
        wires(j).points=get_param(root,'Points');
        wires(j).line=propertiesOf(root,{'Name','Tag','Description','FontName','FontSize','FontWeight','FontAngle'});
        wires(j).port=propertiesOf(src,{'ShowPropagatedSignals','DataLogging','DataLoggingNameMode', ...
            'DataLoggingName','DataLoggingDecimateData','DataLoggingDecimation','DataLoggingSampleTime', ...
            'DataLoggingLimitDataPoints','DataLoggingMaxPoints','TestPoint','MustResolveToSignalObject'});
    end
    state(k)=struct('value',get_param(b.block,b.param),'wires',wires);
end
end

function pins=suffix(b)
ph=get_param(b.block,'PortHandles'); pins=ph.(b.side); pins=pins(b.first:end);
end

function out=propertiesOf(h,names)
out=struct();
for k=1:numel(names), out.(names{k})=get_param(h,names{k}); end
end

function putProperties(h,props)
for name=fieldnames(props).'
    key=name{1}; val=props.(key);
    if ~isequaln(get_param(h,key),val), set_param(h,key,val); end
end
end

function actual=transition(plan,from,to,replay)
% Guard both sides: after a removal the former peer may have been rewired
% outside the toolbox. Never detach that new wire while replaying history.
if ~isequaln(capture(plan),from)
    error('simunanju:bus:ChangedBus','Bus wiring or metadata changed since the previous action.');
end
for k=1:numel(to)
    for peer=reshape(setdiff([to(k).wires.peer],[from(k).wires.peer]),1,[])
        if peer>0 && get_param(peer,'Line')>0
            error('simunanju:bus:ChangedBus','An endpoint needed for undo is already in use.');
        end
    end
end
model=bdroot(plan(1).block); dirty=get_param(model,'Dirty');
try
    writeState(plan,to,replay);
    actual=capture(plan);
    expected=to;
    if ~replay
        for k=1:numel(to)
            for j=1:numel(to(k).wires), expected(k).wires(j).points=actual(k).wires(j).points; end
        end
    end
    assert(isequaln(actual,expected),'simunanju:bus:Readback','Bus endpoints or signal attributes did not match.');
catch ME
    try
        writeState(plan,from,true);
        assert(isequaln(capture(plan),from),'simunanju:bus:Rollback','Failed to restore the original bus.');
        set_param(model,'Dirty',dirty);
    catch rollback
        ME=addCause(ME,rollback);
    end
    rethrow(ME);
end
end

function writeState(plan,state,replay)
for k=1:numel(plan)
    b=plan(k);
    for pin=reshape(suffix(b),1,[])
        l=get_param(pin,'Line'); if l>0, delete_line(l); end
    end
    if ~strcmp(get_param(b.block,b.param),state(k).value), set_param(b.block,b.param,state(k).value); end
    pins=suffix(b); sys=get_param(b.block,'Parent');
    assert(numel(pins)==numel(state(k).wires),'simunanju:bus:PortCount','Unexpected port count.');
    for j=1:numel(pins)
        w=state(k).wires(j); if w.peer<=0, continue; end
        if strcmp(b.side,'Inport'), src=w.peer; dst=pins(j); else, src=pins(j); dst=w.peer; end
        l=add_line(sys,src,dst,'autorouting','on');
        putProperties(l,w.line); putProperties(src,w.port);
        if replay, set_param(l,'Points',w.points); end
    end
end
end

function fed=fedSelectors(creatorH)
% Only a Signal Conversion passes the same names through. A second creator
% introduces a different namespace, even if a selector there names this leaf.
fed=strings(0,1);
blocks=creatorH;
while ~isempty(blocks)
    b=blocks(1); blocks(1)=[];
    ph=get_param(b,'PortHandles');
    stack=get_param(ph.Outport,'Line');
    while ~isempty(stack)
        l=stack(1); stack(1)=[];
        if l<=0
            error('simunanju:bus:InvalidLine','The bus has no output connection.');
        end
        ch=get_param(l,'LineChildren'); ch=ch(ch>0);
        if ~isempty(ch)
            stack=[stack(:);ch(:)]; %#ok<AGROW>
            continue
        end
        d=get_param(l,'DstPortHandle');
        if isempty(d)||any(d<=0)
            error('simunanju:bus:InvalidLine','The bus has a dangling branch.');
        end
        for dp=reshape(d,1,[])
            nb=get_param(dp,'Parent');
            switch get_param(nb,'BlockType')
                case 'BusSelector'
                    fed(end+1,1)=string(nb); %#ok<AGROW>
                case 'SignalConversion'
                    blocks(end+1)=get_param(nb,'Handle'); %#ok<AGROW>
                case 'BusCreator'
                    error('simunanju:bus:NestedBus','The bus is nested in %s.',nb);
                case 'Terminator'
                    % No downstream use.
                otherwise
                    error('simunanju:bus:UnresolvedConsumer','Cannot prove the effects of changing the bus at %s.',nb);
            end
        end
    end
end
fed=unique(fed);
end

function named=namedSelectors(model,elementName)
sel=find_system(model,'BlockType','BusSelector');
if ischar(sel), sel={sel}; end
named=strings(0,1);
for k=1:numel(sel)
    sigs=strtrim(split(string(get_param(sel{k},'OutputSignals')),","));
    if any(sigs==elementName), named(end+1,1)=string(sel{k}); end %#ok<AGROW>
end
end

function src=busSource(bsPath)
% Bus Creator that feeds this selector, or empty when the input is not a bus
% creator's output (a subsystem boundary, a From block, ...).
src=[];
b=getSimulinkBlockHandle(char(bsPath));
if b<=0, return; end
ph=get_param(b,'PortHandles');
if isempty(ph.Inport)||ph.Inport(1)==-1, return; end
l=get_param(ph.Inport(1),'Line');
if l<=0, return; end
root=lineRoot(l); sp=get_param(root,'SrcPortHandle');
if isempty(sp)||sp<=0, return; end
parent=get_param(sp,'Parent');
if strcmp(get_param(parent,'BlockType'),'BusCreator'), src=parent; end
end

function redoBusElement(original,before,installed,elementName)
plan=preflight(original(1).block,elementName);
if ~isequal(plan,original)
    error('simunanju:bus:ChangedBus','Bus element connections changed since undo.');
end
transition(plan,before,installed,true);
end

function r=lineRoot(l)
r=l; p=get_param(r,'LineParent');
while p>0, r=p; p=get_param(r,'LineParent'); end
end
