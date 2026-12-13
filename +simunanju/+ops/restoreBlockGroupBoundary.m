function restoreBlockGroupBoundary(boundary,srcSys)
%RESTOREBLOCKGROUPBOUNDARY Recreate the original boundary lines inside srcSys.
if isfield(boundary,'before')
    restoreWiring(boundary.before);
    if isfield(boundary,'parentBefore'),restoreWiring(boundary.parentBefore);end
    return
end
preSrc=simunanju.ops.orphanLines(srcSys);
preParent=simunanju.ops.orphanLines(bdroot(srcSys));
for k=1:numel(boundary.in)
    e=boundary.in(k);
    clearDest(string(srcSys)+"/"+e.name,e.idx);
    lh=add_line(char(srcSys),char(relSpec(e.origPath,e.origIdx,srcSys)), ...
        char(relSpec(e.name,e.idx,srcSys)),'autorouting','on');
    setLine(lh,e.pts,e.lineName);
end
for k=1:numel(boundary.out)
    e=boundary.out(k);
    clearDest(e.origPath,e.origIdx);
    lh=add_line(char(srcSys),char(relSpec(e.name,e.idx,srcSys)), ...
        char(relSpec(e.origPath,e.origIdx,srcSys)),'autorouting','on');
    setLine(lh,e.pts,e.lineName);
end
if isfield(boundary,'portIn')&&~isempty(boundary.portIn)
    parent=string(get_param(char(srcSys),'Parent'));
    for k=1:numel(boundary.portIn)
        e=boundary.portIn(k);
        lh=add_line(char(parent),char(relSpec(e.srcPath,e.srcIdx,parent)), ...
            char(relSpec(srcSys,e.portIdx,parent)),'autorouting','on');
        setLine(lh,e.pts,e.lineName);
    end
end
if isfield(boundary,'portOut')&&~isempty(boundary.portOut)
    parent=string(get_param(char(srcSys),'Parent'));
    for k=1:numel(boundary.portOut)
        e=boundary.portOut(k);
        clearDest(e.path,e.idx);
        lh=add_line(char(parent),char(relSpec(srcSys,e.portIdx,parent)), ...
            char(relSpec(e.path,e.idx,parent)),'autorouting','on');
        setLine(lh,e.pts,e.lineName);
    end
end
simunanju.ops.removeOrphanLines(srcSys,preSrc);
simunanju.ops.removeOrphanLines(bdroot(srcSys),preParent);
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

function setLine(lh,pts,nm)
if lh<=0, return; end
try
    set_param(lh,'Points',pts);
catch
end
if strlength(nm)>0
    try
        set_param(lh,'Name',char(nm));
    catch
    end
end
end

function s=relSpec(blockPath,idx,sys)
b=string(blockPath); prefix=string(sys)+"/";
if startsWith(b,prefix), b=extractAfter(b,strlength(prefix)); end
s=b+"/"+string(idx);
end
