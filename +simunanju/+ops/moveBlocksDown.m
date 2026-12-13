function report=moveBlocksDown(ctx,blocks,opts)
%MOVEBLOCKSDOWN Move selected blocks into a child subsystem and preserve boundary signals.
% Port blocks and ordinary blocks may be selected together.
arguments
    ctx
    blocks
    opts (1,1) struct = struct()
end
defaults=struct('Target',"");
for f=reshape(fieldnames(defaults),1,[])
    if ~isfield(opts,f{1}), opts.(f{1})=defaults.(f{1}); end
end
handles=resolveHandles(blocks);
if isempty(handles)
    error('simunanju:move:NoSelection','Select at least one block.');
end
srcSys=string(ctx.SystemPath);
if ~strcmp(get_param(handles(1),'Parent'),char(srcSys))
    error('simunanju:move:Selection','Select blocks directly inside the current system.');
end
target=chooseTarget(srcSys,string(opts.Target));
if strlength(target)==0, report=struct(); return; end
names=arrayfun(@(h) string(get_param(h,'Name')),handles);
isPort=arrayfun(@(h) any(strcmp(get_param(h,'BlockType'),{'Inport','Outport'})),handles);
srcPaths=srcSys+"/"+names;
targetPaths=target+"/"+names;
portIdx=find(isPort); ordinaryIdx=find(~isPort);
assert(~any(srcPaths==target),'simunanju:move:Target','不能将目标子系统移入其自身。');
report=struct('from',srcSys,'to',target,'moved',targetPaths,'dryRun',ctx.DryRun);
if ctx.DryRun,return;end
before={captureWiring(target),captureWiring(srcSys)};
if isempty(portIdx)
    [~,boundary]=simunanju.ops.moveBlockGroup(handles,target);
    created=simunanju.ops.applyBlockGroupBoundary(boundary,target);
    box=simunanju.ops.StateBox(created);
    try
        pushMove(ctx,before,"向下移动块", ...
            @() undoOrdinary(targetPaths,srcSys,boundary,box), ...
            @() redoOrdinary(srcPaths,target,boundary,box));
    catch ME
        undoOrdinary(targetPaths,srcSys,boundary,box); rethrow(ME);
    end
    return
end
if isempty(ordinaryIdx)
    r=simunanju.ops.movePortBlocks(handles,target);
    box=simunanju.ops.StateBox(r.created);
    try
        pushMove(ctx,before,"向下移动端口块", ...
            @() undoPortOnly(srcSys,target,names,r,box), ...
            @() redoPortOnly(srcPaths,target,box));
    catch ME
        undoPortOnly(srcSys,target,names,r,box); rethrow(ME);
    end
    return
end
portHandles=handles(portIdx); ordinaryHandles=handles(ordinaryIdx);
portNames=names(portIdx); ordinaryNames=names(ordinaryIdx);
portSrcPaths=srcSys+"/"+portNames; portTargetPaths=target+"/"+portNames;
ordSrcPaths=srcSys+"/"+ordinaryNames; ordTargetPaths=target+"/"+ordinaryNames;
rp=simunanju.ops.movePortBlocks(portHandles,target);
boxP=simunanju.ops.StateBox(rp.created);
[~,boundary]=simunanju.ops.moveBlockGroup(ordinaryHandles,target);
created=simunanju.ops.applyBlockGroupBoundary(boundary,target);
boxO=simunanju.ops.StateBox(created);
try
    pushMove(ctx,before,"向下移动块（含端口）", ...
        @() undoMixed(ordTargetPaths,srcSys,boundary,boxO,srcSys,target,portNames,rp,boxP), ...
        @() redoMixed(ordSrcPaths,ordTargetPaths,boundary,boxO,portSrcPaths,portTargetPaths,boxP,target));
catch ME
    undoMixed(ordTargetPaths,srcSys,boundary,boxO,srcSys,target,portNames,rp,boxP);
    rethrow(ME);
end
end

function undoMixed(ordTargetPaths,srcSys,boundary,boxO,portSrcSys,portDestSys,portNames,rp,boxP)
undoOrdinary(ordTargetPaths,srcSys,boundary,boxO);
undoPortOnly(portSrcSys,portDestSys,portNames,rp,boxP);
end

function redoMixed(ordSrcPaths,ordTargetPaths,boundary,boxO,portSrcPaths,portTargetPaths,boxP,target)
redoPortOnly(portSrcPaths,target,boxP);
redoOrdinary(ordSrcPaths,target,boundary,boxO);
end

function undoPortOnly(srcSys,destSys,names,r,box)
simunanju.ops.undoPortBlocks(srcSys,destSys,names,r.entries,r.order,box.Value);
box.Value={};
end

function redoPortOnly(srcPaths,destSys,box)
r2=simunanju.ops.movePortBlocks(srcPaths,destSys);
box.Value=r2.created;
end

function undoOrdinary(targetPaths,srcSys,boundary,box)
for k=numel(box.Value):-1:1
    simunanju.ops.removeCreatedPath(box.Value{k});
end
box.Value={};
simunanju.ops.moveBlockGroup(targetPaths,srcSys);
simunanju.ops.restoreBlockGroupBoundary(boundary,srcSys);
end

function redoOrdinary(srcPaths,destSys,boundary,box) %#ok<INUSD>
simunanju.ops.moveBlockGroup(srcPaths,destSys);
box.Value=simunanju.ops.applyBlockGroupBoundary(boundary,destSys);
end

function target=chooseTarget(srcSys,requested)
subs=find_system(char(srcSys),'SearchDepth',1,'Type','Block','BlockType','SubSystem');
if ischar(subs), subs={subs}; end
subs=subs(~strcmp(subs,char(srcSys)));
if isempty(subs)
    error('simunanju:move:NoTarget','The current system has no child subsystem.');
end
if strlength(requested)>0
    if any(strcmp(subs,char(requested)))
        target=string(requested); return;
    end
    error('simunanju:move:Target','The requested target is not a child subsystem.');
end
[sel,ok]=listdlg('PromptString','选择目标子系统：','SelectionMode','single', ...
    'ListString',cellstr(string(subs)),'ListSize',[420 180]);
if ~ok, target=""; return; end
target=string(subs{sel});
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
