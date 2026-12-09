function report=removeBusElement(ctx,lineHandle,elementName)
%REMOVEBUSELEMENT Remove one element from a bus signal and its downstream uses.
% Traces the bus line to its Bus Creator, removes the element input, shrinks
% the creator, and updates all downstream Bus Selectors. Undo restores the
% full graphical state from a snapshot.
arguments
    ctx
    lineHandle (1,1) double
    elementName (1,1) string
end
report=struct('element',elementName,'removedLines',0,'updatedSelectors',0, ...
    'dryRun',ctx.DryRun);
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
% Remove the element input line.
l=get_param(cph.Inport(idx),'Line');
if l>0, delete_line(lineRoot(l)); end
report.removedLines=report.removedLines+1;
% Shrink the Bus Creator.
set_param(creatorH,'Inputs',num2str(nInputs-1));
% Update downstream Bus Selectors: remove the element from OutputSignals.
selectors=find_system(model,'BlockType','BusSelector');
if ischar(selectors), selectors={selectors}; end
for k=1:numel(selectors)
    bs=selectors{k};
    sigs=strtrim(split(string(get_param(bs,'OutputSignals')),","));
    sigs=sigs(strlength(sigs)>0);
    ei=find(sigs==elementName,1);
    if isempty(ei), continue; end
    bsH=get_param(bs,'Handle');
    bph=get_param(bsH,'PortHandles');
    if ei<=numel(bph.Outport)
        ol=get_param(bph.Outport(ei),'Line');
        if ol>0, delete_line(lineRoot(ol)); end
        report.removedLines=report.removedLines+1;
    end
    keep=sigs([1:ei-1 ei+1:numel(sigs)]);
    set_param(bsH,'OutputSignals',char(strjoin(keep,",")));
    report.updatedSelectors=report.updatedSelectors+1;
end
try
    ctx.push("删除总线元素", ...
        @() simunanju.ops.restoreGraphicalSnapshot(snapshot), ...
        @() redoBusElement(model,srcBlock,elementName));
catch ME
    simunanju.ops.restoreGraphicalSnapshot(snapshot); rethrow(ME);
end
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
selectors=find_system(model,'BlockType','BusSelector');
if ischar(selectors), selectors={selectors}; end
for k=1:numel(selectors)
    bs=selectors{k};
    sigs=strtrim(split(string(get_param(bs,'OutputSignals')),","));
    sigs=sigs(strlength(sigs)>0);
    ei=find(sigs==elementName,1);
    if isempty(ei), continue; end
    bsH=get_param(bs,'Handle');
    bph=get_param(bsH,'PortHandles');
    if ei<=numel(bph.Outport)
        ol=get_param(bph.Outport(ei),'Line');
        if ol>0, delete_line(lineRoot(ol)); end
    end
    keep=sigs([1:ei-1 ei+1:numel(sigs)]);
    set_param(bsH,'OutputSignals',char(strjoin(keep,",")));
end
end

function r=lineRoot(l)
r=l; p=get_param(r,'LineParent');
while p>0, r=p; p=get_param(r,'LineParent'); end
end
