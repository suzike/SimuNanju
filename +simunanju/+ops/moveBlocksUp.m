function report=moveBlocksUp(ctx,blocks,opts)
%MOVEBLOCKSUP Move selected blocks to the parent system and preserve boundary signals.
% Port blocks and ordinary blocks may be selected together; ports are moved
% first, then ordinary blocks, so internal connections become cross-hierarchy
% links that are bridged automatically.
arguments
    ctx
    blocks
    opts (1,1) struct = struct() %#ok<INUSA>
end
handles=resolveHandles(blocks);
if isempty(handles)
    error('simunanju:move:NoSelection','Select at least one block.');
end
srcSys=string(ctx.SystemPath);
if ~strcmp(get_param(handles(1),'Parent'),char(srcSys))
    error('simunanju:move:Selection','Select blocks directly inside the current system.');
end
destSys=string(get_param(char(srcSys),'Parent'));
if strlength(destSys)==0||destSys==srcSys
    error('simunanju:move:NoParent','The current system has no parent.');
end
names=arrayfun(@(h) string(get_param(h,'Name')),handles);
isPort=arrayfun(@(h) any(strcmp(get_param(h,'BlockType'),{'Inport','Outport'})),handles);
srcPaths=srcSys+"/"+names;
destPaths=destSys+"/"+names;
portIdx=find(isPort); ordinaryIdx=find(~isPort);
report=struct('from',srcSys,'to',destSys,'moved',destPaths,'dryRun',ctx.DryRun);
if ctx.DryRun,return;end
before={captureWiring(srcSys),captureWiring(destSys)};
if isempty(portIdx)
    [~,boundary]=simunanju.ops.moveBlockGroup(handles,destSys);
    created=simunanju.ops.applyBlockGroupBoundary(boundary,destSys);
    box=simunanju.ops.StateBox(created);
    try
        pushMove(ctx,before,"向上移动块", ...
            @() undoOrdinary(destPaths,srcSys,boundary,box), ...
            @() redoOrdinary(srcPaths,destSys,boundary,box));
    catch ME
        undoOrdinary(destPaths,srcSys,boundary,box); rethrow(ME);
    end
    return
end
if isempty(ordinaryIdx)
    r=simunanju.ops.movePortBlocks(handles,destSys);
    box=simunanju.ops.StateBox(r.created);
    try
        pushMove(ctx,before,"向上移动端口块", ...
            @() undoPortOnly(srcSys,destSys,names,r,box), ...
            @() redoPortOnly(srcPaths,destSys,box));
    catch ME
        undoPortOnly(srcSys,destSys,names,r,box); rethrow(ME);
    end
    return
end
% Mixed: move ports first, then ordinary blocks.
portHandles=handles(portIdx); ordinaryHandles=handles(ordinaryIdx);
portNames=names(portIdx); ordinaryNames=names(ordinaryIdx);
portSrcPaths=srcSys+"/"+portNames; portDestPaths=destSys+"/"+portNames;
ordSrcPaths=srcSys+"/"+ordinaryNames; ordDestPaths=destSys+"/"+ordinaryNames;
rp=simunanju.ops.movePortBlocks(portHandles,destSys);
boxP=simunanju.ops.StateBox(rp.created);
[~,boundary]=simunanju.ops.moveBlockGroup(ordinaryHandles,destSys);
created=simunanju.ops.applyBlockGroupBoundary(boundary,destSys);
boxO=simunanju.ops.StateBox(created);
try
    pushMove(ctx,before,"向上移动块（含端口）", ...
        @() undoMixed(ordDestPaths,srcSys,boundary,boxO,portSrcPaths,portDestPaths,portNames,rp,boxP,destSys), ...
        @() redoMixed(ordSrcPaths,ordDestPaths,boundary,boxO,portSrcPaths,portDestPaths,boxP,destSys));
catch ME
    undoMixed(ordDestPaths,srcSys,boundary,boxO,portSrcPaths,portDestPaths,portNames,rp,boxP,destSys);
    rethrow(ME);
end
end

function undoMixed(ordDestPaths,srcSys,boundary,boxO,portSrcPaths,portDestPaths,portNames,rp,boxP,destSys)
undoOrdinary(ordDestPaths,srcSys,boundary,boxO);
undoPortOnly(srcSys,destSys,portNames,rp,boxP);
end

function redoMixed(ordSrcPaths,ordDestPaths,boundary,boxO,portSrcPaths,portDestPaths,boxP,destSys)
redoPortOnly(portSrcPaths,destSys,boxP);
redoOrdinary(ordSrcPaths,destSys,boundary,boxO);
end

function undoPortOnly(srcSys,destSys,names,r,box)
simunanju.ops.undoPortBlocks(srcSys,destSys,names,r.entries,r.order,box.Value);
box.Value={};
end

function redoPortOnly(srcPaths,destSys,box)
r2=simunanju.ops.movePortBlocks(srcPaths,destSys);
box.Value=r2.created;
end

function undoOrdinary(destPaths,srcSys,boundary,box) %#ok<INUSD>
for k=numel(box.Value):-1:1
    simunanju.ops.removeCreatedPath(box.Value{k});
end
box.Value={};
simunanju.ops.moveBlockGroup(destPaths,srcSys);
simunanju.ops.restoreBlockGroupBoundary(boundary,srcSys);
end

function redoOrdinary(srcPaths,destSys,boundary,box) %#ok<INUSD>
simunanju.ops.moveBlockGroup(srcPaths,destSys);
box.Value=simunanju.ops.applyBlockGroupBoundary(boundary,destSys);
end

function handles=resolveHandles(blocks)
handles=zeros(0,1);
items=blocks; if ~iscell(items), items=num2cell(items); end
for k=1:numel(items)
    b=items{k};
    if isnumeric(b), h=double(b);
    elseif ischar(b)||isstring(b)
        h=getSimulinkBlockHandle(char(b));
        if h<=0, h=get_param(char(b),'Handle'); end
    else, continue
    end
    if ishandle(h)&&h>0, handles(end+1,1)=h; end %#ok<AGROW>
end
handles=unique(handles,'stable');
end
