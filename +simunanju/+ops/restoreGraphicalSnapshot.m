function restoreGraphicalSnapshot(state)
%RESTOREGRAPHICALSNAPSHOT Recreate missing ports, port order and line leaves.
for k=1:numel(state.ports)
    e=state.ports(k);
    if getSimulinkBlockHandle(char(e.path))>0, continue; end
    try
        add_block(['built-in/' char(e.type)],char(e.path),'Position',e.pos);
    catch
        continue
    end
    applyProps(char(e.path),e.props);
end
% Restore port numbers per system/type by matching names.
for s=1:numel(state.systems)
    sys=state.systems(s);
    restoreOrder(sys);
end
% Restore missing Goto/From virtual blocks.
if isfield(state,'virtual')
    for k=1:numel(state.virtual)
        e=state.virtual(k);
        if getSimulinkBlockHandle(char(e.path))>0, continue; end
        try
            add_block(['built-in/' char(e.type)],char(e.path),'Position',e.pos);
        catch
            continue
        end
        if isfield(e.props,'GotoTag')
            try
                set_param(char(e.path),'GotoTag',e.props.GotoTag);
            catch
            end
        end
        f=fieldnames(e.props);
        for j=1:numel(f)
            if strcmp(f{j},'GotoTag'), continue; end
            try
                set_param(char(e.path),f{j},e.props.(f{j}));
            catch
            end
        end
    end
end
% Restore bus block parameters.
if isfield(state,'busBlocks')
    for k=1:numel(state.busBlocks)
        e=state.busBlocks(k);
        if getSimulinkBlockHandle(char(e.path))<=0, continue; end
        f=fieldnames(e.params);
        for j=1:numel(f)
            try
                set_param(char(e.path),f{j},e.params.(f{j}));
            catch
            end
        end
    end
end
% Restore missing lines.
for k=1:numel(state.lines)
    e=state.lines(k);
    b=getSimulinkBlockHandle(char(e.dstPath));
    if b<=0, continue; end
    ph=get_param(b,'PortHandles');
    if e.dstIdx>numel(ph.Inport), continue; end
    dp=ph.Inport(e.dstIdx);
    l=get_param(dp,'Line');
    if l>0
        sp=get_param(lineRoot(l),'SrcPortHandle');
        srcParent=""; srcIdx=0;
        if isscalar(sp)&&sp>0
            srcParent=string(get_param(sp,'Parent'));
            srcIdx=find(get_param(srcParent,'PortHandles').Outport==sp,1);
        end
        if srcParent==e.srcPath&&srcIdx==e.srcIdx, continue; end
        try
            delete_line(l);
        catch
        end
    end
    try
        lh=add_line(char(e.sys),char(relSpec(e.srcPath,e.srcIdx,e.sys)), ...
            char(relSpec(e.dstPath,e.dstIdx,e.sys)),'autorouting','on');
    catch
        continue
    end
    try
        set_param(lh,'Points',e.pts);
    catch
    end
    % Selector labels come from OutputSignals. R2023b rejects even an
    % assignment of the same label; verify that pin instead of writing it.
    if strlength(e.name)>0 && ~strcmp(get_param(lh,'Name'),e.name)
        if strcmp(get_param(e.srcPath,'BlockType'),'BusSelector')
            error('simunanju:restore:BusLabel','Unexpected derived label on %s/%d: expected %s, got %s.', ...
                e.srcPath,e.srcIdx,e.name,get_param(lh,'Name'));
        end
        set_param(lh,'Name',char(e.name));
    end
    if isfield(e,'outputProps')
        ph=get_param(char(e.srcPath),'PortHandles'); sp=ph.Outport(e.srcIdx);
        for key=fieldnames(e.outputProps).'
            value=e.outputProps.(key{1});
            if ~isequaln(get_param(sp,key{1}),value),set_param(sp,key{1},value);end
        end
    end
end
if isfield(state,'wiring'),restoreWiring(state.wiring);end
end

function restoreOrder(sys)
entries=sys.entries;
paths=strings(numel(entries),1);
for k=1:numel(entries), paths(k)=entries(k).path; end
target=zeros(numel(entries),1);
for k=1:numel(entries), target(k)=entries(k).port; end
cur=zeros(numel(entries),1);
for k=1:numel(entries)
    if getSimulinkBlockHandle(char(paths(k)))<=0, cur(k)=-1; continue; end
    cur(k)=str2double(get_param(char(paths(k)),'Port'));
end
for p=1:numel(entries)
    k=find(target==p,1);
    if isempty(k)||cur(k)<0||cur(k)==p, continue; end
    try
        set_param(char(paths(k)),'Port',num2str(p));
    catch
    end
    for j=1:numel(entries)
        if getSimulinkBlockHandle(char(paths(j)))>0
            cur(j)=str2double(get_param(char(paths(j)),'Port'));
        end
    end
end
end

function applyProps(h,props)
f=fieldnames(props);
for k=1:numel(f)
    try
        set_param(h,f{k},props.(f{k}));
    catch
    end
end
end

function s=relSpec(blockPath,idx,sys)
b=string(blockPath); prefix=string(sys)+"/";
if startsWith(b,prefix), b=extractAfter(b,strlength(prefix)); end
s=b+"/"+string(idx);
end

function r=lineRoot(l)
r=l; p=get_param(r,'LineParent');
while p>0, r=p; p=get_param(r,'LineParent'); end
end
