function report=removeBusElement(ctx,lineHandle,elementName)
%REMOVEBUSELEMENT Remove one element from a bus signal and its downstream uses.
% Traces the bus line to its Bus Creator, removes the element input, shrinks
% the creator, and updates the Bus Selectors actually fed by THAT bus. A
% selector on an unrelated bus that happens to use the same leaf name is left
% alone; when a selector naming the element cannot be proven to belong to
% another bus, the action refuses before writing instead of corrupting it.
% Undo restores the full graphical state from a snapshot.
arguments
    ctx
    lineHandle (1,1) double
    elementName (1,1) string
end
report=struct('element',elementName,'removedLines',0,'updatedSelectors',0, ...
    'untouchedSelectors',strings(0,1),'dryRun',ctx.DryRun);
if ctx.DryRun, return; end
model=bdroot(get_param(lineHandle,'Parent'));
snapshot=simunanju.ops.graphicalSnapshot(model);
% Find the Bus Creator feeding this line.
root=lineRoot(lineHandle);
sp=get_param(root,'SrcPortHandle');
if ~isscalar(sp)||sp<=0
    error('simunanju:bus:NoSource','The bus line has no source port.');
end
srcBlock=string(get_param(sp,'Parent'));
if ~strcmp(get_param(srcBlock,'BlockType'),'BusCreator')
    error('simunanju:bus:NotCreator','The bus line source is not a Bus Creator.');
end
creatorH=get_param(char(srcBlock),'Handle');
cph=get_param(creatorH,'PortHandles');
nInputs=numel(cph.Inport);
% Find which input carries the named element.
inputNames=strings(nInputs,1);
for k=1:nInputs
    l=get_param(cph.Inport(k),'Line');
    if l>0
        inputNames(k)=string(get_param(lineRoot(l),'Name'));
    end
    if strlength(inputNames(k))==0
        inputNames(k)="element"+string(k);
    end
end
idx=find(inputNames==elementName,1);
if isempty(idx)
    error('simunanju:bus:ElementNotFound','Element "%s" not found in the bus.',elementName);
end
% Prove every selector that names the element is on THIS bus or clearly on
% another one, before any mutation.
fed=fedSelectors(creatorH);
unresolved=strings(0,1);
named=namedSelectors(model,elementName);
strangers=setdiff(named,fed);
for k=reshape(strangers,1,[])
    src=busSource(k);
    % Safe only when the selector is provably fed by a DIFFERENT bus creator.
    if isempty(src)||strcmp(getfullname(src),char(srcBlock))
        unresolved(end+1,1)=k; %#ok<AGROW>
    end
end
if ~isempty(unresolved)
    error('simunanju:bus:UnresolvedSelector', ...
        ['无法证明这些 Bus Selector 属于本总线，删除会破坏它们；已在写入前中止：%s'], ...
        strjoin(cellfun(@rel,unresolved,'UniformOutput',false),', '));
end
% Remove the element input line.
l=get_param(cph.Inport(idx),'Line');
if l>0, delete_line(lineRoot(l)); end
report.removedLines=report.removedLines+1;
% Shrink the Bus Creator.
set_param(creatorH,'Inputs',num2str(nInputs-1));
% Update only the selectors fed by this creator.
for k=reshape(fed,1,[])
    [removed,done]=dropElement(k,elementName);
    report.removedLines=report.removedLines+removed;
    report.updatedSelectors=report.updatedSelectors+done;
end
report.untouchedSelectors=reshape(strangers,1,[]);
ctx.push("删除总线元素", ...
    @() simunanju.ops.restoreGraphicalSnapshot(snapshot), ...
    @() redoBusElement(model,srcBlock,elementName)); %#ok<NASGU>
end

function [removed,done]=dropElement(bsPath,elementName)
removed=0; done=0;
sigs=strtrim(split(string(get_param(bsPath,'OutputSignals')),","));
sigs=sigs(strlength(sigs)>0);
ei=find(sigs==elementName,1);
if isempty(ei), return; end
bsH=get_param(bsPath,'Handle');
bph=get_param(bsH,'PortHandles');
if ei<=numel(bph.Outport)
    ol=get_param(bph.Outport(ei),'Line');
    if ol>0, delete_line(lineRoot(ol)); removed=removed+1; end
end
keep=sigs([1:ei-1 ei+1:numel(sigs)]);
set_param(bsH,'OutputSignals',char(strjoin(keep,",")));
done=1;
end

function fed=fedSelectors(creatorH)
% Bus Selectors reached from this creator's output without crossing a block
% whose bus semantics we cannot follow. Subsystem boundaries and other blocks
% end the traversal: they consume the bus as a whole.
fed=strings(0,1);
blocks={getfullname(creatorH)};
while ~isempty(blocks)
    b=blocks{1}; blocks(1)=[];
    ph=get_param(b,'PortHandles');
    for p=reshape(ph.Outport,1,[])
        if p==-1, continue; end
        stack=get_param(p,'Line');
        while ~isempty(stack)
            l=stack(1); stack(1)=[];
            if l<=0, continue; end
            ch=get_param(l,'LineChildren'); ch=ch(ch>0);
            stack=[stack;ch(:)]; %#ok<AGROW>
            d=get_param(l,'DstPortHandle');
            for dp=reshape(d,1,[])
                if dp==-1, continue; end
                nb=getfullname(get_param(dp,'Parent'));
                type=get_param(nb,'BlockType');
                if strcmp(type,'BusSelector')
                    fed(end+1,1)=string(nb); %#ok<AGROW>
                elseif ismember(type,{'BusCreator','SignalConversion'})
                    if ~any(strcmp(nb,blocks)), blocks{end+1}=nb; end %#ok<AGROW>
                end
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

function s=rel(p)
h=getSimulinkBlockHandle(char(p));
if h<=0, s=char(p); return; end
s=getfullname(h);
end

function redoBusElement(model,srcBlock,elementName)
creatorH=getSimulinkBlockHandle(char(srcBlock));
if creatorH<=0, return; end
cph=get_param(creatorH,'PortHandles');
nInputs=numel(cph.Inport);
inputNames=strings(nInputs,1);
for k=1:nInputs
    l=get_param(cph.Inport(k),'Line');
    if l>0, inputNames(k)=string(get_param(lineRoot(l),'Name')); end
    if strlength(inputNames(k))==0, inputNames(k)="element"+string(k); end
end
idx=find(inputNames==elementName,1);
if isempty(idx), return; end
l=get_param(cph.Inport(idx),'Line');
if l>0, delete_line(lineRoot(l)); end
set_param(creatorH,'Inputs',num2str(nInputs-1));
fed=fedSelectors(creatorH);
for k=reshape(fed,1,[]), dropElement(k,elementName); end
end

function r=lineRoot(l)
r=l; p=get_param(r,'LineParent');
while p>0, r=p; p=get_param(r,'LineParent'); end
end
