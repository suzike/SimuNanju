function separateOverlaps(scope,axis)
%SEPARATEOVERLAPS Move only overlapping blocks along one axis. A conservative
% alternative when rerouting an otherwise hand-arranged signal bank adds bends.
g=simunanju.layout.buildGraph(scope); n=numel(g.blocks); if n<2, return; end
pos=cell2mat(cellfun(@(b) get_param(b,'Position'),g.blocks(:),'UniformOutput',false)); original=pos;
if axis==1, cross=2; else, cross=1; end
[~,order]=sortrows(pos,[axis cross]);
for k=reshape(order,1,[])
    p=pos(k,:); neighbors=find(pos(:,cross)<p(cross+2) & pos(:,cross+2)>p(cross));
    neighbors(neighbors==k)=[]; q=pos(neighbors,:);
    if isempty(q) || ~any(q(:,axis)<p(axis+2)&q(:,axis+2)>p(axis)),continue;end
    width=p(axis+2)-p(axis); low=q(:,axis)-width-8; high=q(:,axis+2)+8;
    cand=unique([low;high]); cand=cand(abs(cand-p(axis))<=max(2*width,90));
    gapOK=arrayfun(@(v) all(v+width<=q(:,axis)-8 | v>=q(:,axis+2)+8),cand);
    cand=cand(gapOK); if isempty(cand),continue;end
    [~,idx]=min(abs(cand-p(axis))); pos(k,[axis axis+2])=[cand(idx),cand(idx)+width];
end
for i=1:n
    if ~isequal(pos(i,:),original(i,:)), set_param(g.blocks{i},'Position',pos(i,:)); end
end
end
