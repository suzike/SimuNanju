function report=splitSubsystemParallel(ctx,blocks,opts)
%SPLITSUBSYSTEMPARALLEL Move selected blocks into a new subsystem beside the current one.
% The blocks are first wrapped into a subsystem inside the current system, then
% that subsystem is moved to the parent with boundary-aware rewiring. Undo
% moves it back, restores its original interface lines and expands it again.
arguments
    ctx
    blocks
    opts (1,1) struct = struct()
end
defaults=struct('Name',"Subsystem");
for f=reshape(fieldnames(defaults),1,[])
    if ~isfield(opts,f{1}), opts.(f{1})=defaults.(f{1}); end
end
handles=resolveHandles(blocks);
if isempty(handles)
    error('simunanju:split:NoSelection','Select at least one block.');
end
srcSys=string(ctx.SystemPath);
for k=1:numel(handles)
    if string(get_param(handles(k),'Parent'))~=srcSys
        error('simunanju:split:Selection','Select blocks directly inside the current system.');
    end
end
parent=string(get_param(char(srcSys),'Parent'));
if strlength(parent)==0
    % At the model root there is no "beside this system": a parallel split is
    % exactly a subsystem created in this layer. Delegate so the operation is
    % available at the top level instead of refusing it.
    r=simunanju.ops.createSubsystemFromBlocks(ctx,handles,struct('Name',opts.Name));
    r.sourceSystem=srcSys; r.parent=srcSys;
    report=r;
    return
end
if ctx.DryRun
    report=struct('created',"",'sourceSystem',srcSys,'parent',parent,'moved',strings(0,1),'dryRun',true);
    return
end
srcPaths=arrayfun(@(h)string(getfullname(h)),handles);
nName=uniqueName(srcSys,parent,string(opts.Name));
original=captureWiring(srcSys);
originalParent=captureWiring(parent);
Simulink.BlockDiagram.createSubsystem(handles,'Name',char(nName),'MakeNameUnique','off');
N=srcSys+"/"+nName;
if getSimulinkBlockHandle(char(N))<=0
    error('simunanju:split:CreateFailed','Could not create the split subsystem.');
end
nPos=get_param(char(N),'Position');
[r,boundary]=simunanju.ops.moveBlockGroup(N,parent);
Np=parent+"/"+nName;
sPos=get_param(char(srcSys),'Position');
parentPos=[sPos(3)+80 sPos(2) sPos(3)+80+(nPos(3)-nPos(1)) sPos(2)+(nPos(4)-nPos(2))];
try
    set_param(char(Np),'Position',parentPos);
catch
end
created=simunanju.ops.applyBlockGroupBoundary(boundary,parent);
box=simunanju.ops.StateBox(created);
report=struct('created',Np,'sourceSystem',srcSys,'parent',parent, ...
    'moved',r.moved,'dryRun',false);
boundary.original=original;
boundary.originalParent=originalParent;
try
    ctx.push("拆分子系统（并行）", ...
        @() undoParallel(Np,srcSys,boundary,box,nPos), ...
        @() redoParallel(srcPaths,srcSys,parent,nName,boundary,box,parentPos));
catch ME
    undoParallel(Np,srcSys,boundary,box,nPos);
    rethrow(ME);
end
end

function undoParallel(Np,srcSys,boundary,box,nPos)
for k=numel(box.Value):-1:1
    simunanju.ops.removeCreatedPath(box.Value{k});
end
box.Value={};
simunanju.ops.moveBlockGroup(Np,srcSys);
parts=split(Np,"/"); N=srcSys+"/"+parts(end);
if getSimulinkBlockHandle(char(N))>0
    try
        set_param(char(N),'Position',nPos);
    catch
    end
    simunanju.ops.restoreBlockGroupBoundary(boundary,srcSys);
    expandGroupBack(N,boundary.original);
    restoreWiring(boundary.originalParent);
end
end

function redoParallel(srcPaths,srcSys,parent,nName,boundary,box,parentPos)
handles=zeros(numel(srcPaths),1);
for k=1:numel(srcPaths)
    handles(k)=get_param(char(srcPaths(k)),'Handle');
end
Simulink.BlockDiagram.createSubsystem(handles,'Name',char(nName),'MakeNameUnique','off');
N=srcSys+"/"+nName;
simunanju.ops.moveBlockGroup(N,parent);
try
    set_param(char(parent+"/"+nName),'Position',parentPos);
catch
end
box.Value=simunanju.ops.applyBlockGroupBoundary(boundary,parent);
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

function name=uniqueName(sys,parent,base)
name=base; n=1;
while getSimulinkBlockHandle(sys+"/"+name)>0 || getSimulinkBlockHandle(parent+"/"+name)>0
    name=base+"_"+string(n); n=n+1;
end
end
