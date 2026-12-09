function rows=findSignalsByName(scope,query)
%FINDSIGNALSBYNAME Match stored signal labels case-insensitively in the model.
% Returns one row per matching line segment: label, line handle, source block
% and destination blocks. Read-only.
arguments
    scope
    query (1,1) string
end
assert(strlength(query)>0,'simunanju:analysis:Query','Expected a non-empty signal name.');
root=bdroot(getfullname(get_param(scope,'Handle')));
lines=find_system(root,'FindAll','on','Type','line');
rows=struct('label',{},'line',{},'source',{},'destinations',{});
for k=1:numel(lines)
    nm=string(get_param(lines(k),'Name'));
    if strlength(nm)==0||~contains(nm,query,'IgnoreCase',true), continue; end
    src=get_param(lines(k),'SrcPortHandle'); source="";
    if isscalar(src)&&src>0, source=string(get_param(src,'Parent')); end
    d=get_param(lines(k),'DstPortHandle'); dest=strings(0,1);
    for q=reshape(d,1,[])
        if q>0, dest(end+1,1)=string(get_param(q,'Parent')); end %#ok<AGROW>
    end
    rows(end+1)=struct('label',nm,'line',lines(k),'source',source,'destinations',unique(dest)); %#ok<AGROW>
end
end
