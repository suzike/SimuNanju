function restoreLineTree(sys,state)
%RESTORELINETREE Reconnect a captured line tree from its source to destinations.
for j=1:numel(state.dests)
    d=state.dests(j);
    lh=add_line(sys,char(relSpec(state.srcPath,state.srcIdx,sys)), ...
        char(relSpec(d.path,d.idx,sys)),'autorouting','on');
    if strlength(d.name)>0
        try
            set_param(lh,'Name',char(d.name));
        catch
        end
    end
    try
        set_param(lh,'Points',d.pts);
    catch
    end
end
end

function s=relSpec(blockPath,idx,sys)
b=string(blockPath); prefix=string(sys)+"/";
if startsWith(b,prefix), b=extractAfter(b,strlength(prefix)); end
s=b+"/"+string(idx);
end
