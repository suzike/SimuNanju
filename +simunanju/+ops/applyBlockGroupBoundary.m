function created=applyBlockGroupBoundary(boundary,destSys)
%APPLYBLOCKGROUPBOUNDARY Reconnect captured group boundary signals at the destination.
created=cell(0,1);
% Recreating a boundary can leave a branch segment orphaned; keep what was
% already orphaned before this edit and remove only the new leftovers.
preDest=simunanju.ops.orphanLines(destSys);
preRoot=simunanju.ops.orphanLines(bdroot(destSys));
try
    for k=1:numel(boundary.in)
        e=boundary.in(k);
        if strlength(e.extPath)==0, continue; end
        selected=destSys+"/"+e.name;
        clearDest(selected,e.idx);
        base=signalBase(e.lineName,e.name);
        r=simunanju.ops.connectAcrossHierarchy(e.extPath,e.extIdx,selected,e.idx, ...
            struct('PortName',base));
        created{end+1,1}=r; %#ok<AGROW>
    end
    for k=1:numel(boundary.out)
        e=boundary.out(k);
        if strlength(e.extPath)==0, continue; end
        selected=destSys+"/"+e.name;
        clearDest(e.extPath,e.extIdx);
        base=signalBase(e.lineName,e.name);
        r=simunanju.ops.connectAcrossHierarchy(selected,e.idx,e.extPath,e.extIdx, ...
            struct('PortName',base));
        created{end+1,1}=r; %#ok<AGROW>
    end
catch ME
    for k=numel(created):-1:1, simunanju.ops.removeCreatedPath(created{k}); end
    rethrow(ME);
end
simunanju.ops.removeOrphanLines(destSys,preDest);
simunanju.ops.removeOrphanLines(bdroot(destSys),preRoot);
end

function clearDest(path,idx)
b=getSimulinkBlockHandle(char(path));
if b<=0, return; end
ph=get_param(b,'PortHandles');
if idx<=numel(ph.Inport)
    l=get_param(ph.Inport(idx),'Line');
    if l>0, delete_line(l); end
end
end

function base=signalBase(lineName,blockName)
base=lineName;
if strlength(base)==0, base=blockName; end
base=replace(strtrim(string(base)),"/","_");
if strlength(base)==0, base="sig"; end
end
