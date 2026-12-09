function refineLanes(scope,onlyOverlaps)
%REFINELANES Local vertical edits on a disposable copy. Preserve existing columns.
% Only data-port geometry is used; never recreate a branch or delete a signal.
g = simunanju.layout.buildGraph(scope); n = numel(g.blocks);
if n==0, return; end
pos=cell2mat(cellfun(@(b) get_param(b,'Position'),g.blocks(:),'UniformOutput',false));
original=pos; pinned=zeros(0,4);
for i=1:numel(g.portBlocks), pinned(end+1,:)=get_param(g.portBlocks{i},'Position'); end %#ok<AGROW>
e=g.edges; byNode=cell(n,1);
for j=1:size(e,1)
    u=e(j,1); v=e(j,2); ju=e(j,3); iv=e(j,4);
    if u==v || ~isfinite(ju)||~isfinite(iv)||ju<1||iv<1 || ju>numel(g.outOffset{u})||iv>numel(g.inOffset{v}), continue; end
    delta=g.outOffset{u}(ju)-g.inOffset{v}(iv); if ~isfinite(delta), continue; end
    byNode{v}(end+1,:)=[u delta]; byNode{u}(end+1,:)=[v -delta];
end
[~,order]=sortrows(pos,[1 2]);
for pass=1:2
    if pass==2, order=flipud(order); end
    for ii=1:n
        k=order(ii); p=pos(k,:); h=p(4)-p(2);
        nearby=[pos([1:k-1 k+1:n],:);pinned];
        nearby=nearby(nearby(:,1)<p(3)+7 & nearby(:,3)>p(1)-7,:);
        if onlyOverlaps && all(p(2)>=nearby(:,4) | p(4)<=nearby(:,2)), continue; end
        nb=byNode{k}; targets=[]; if ~isempty(nb),targets=pos(nb(:,1),2)+nb(:,2);end
        candidates=unique(round([p(2);targets;nearby(:,2)-h-10;nearby(:,4)+10]));
        candidates=candidates(abs(candidates-original(k,2))<=max(160,2*h));
        if isempty(candidates), continue; end
        costs=zeros(numel(candidates),5);
        for j=1:numel(candidates)
            y=candidates(j); overlaps=nnz(y<nearby(:,4)+6 & y+h>nearby(:,2)-6);
            costs(j,:)=[overlaps,nnz(abs(y-targets)>0.5),sum(abs(y-targets)),abs(y-p(2)),y];
        end
        [~,best]=sortrows(costs); pos(k,[2 4])=candidates(best(1))+[0 h];
    end
end
for i=1:n, if ~isequal(original(i,:),pos(i,:)),set_param(g.blocks{i},'Position',pos(i,:));end,end
if onlyOverlaps,return;end
obstacles=[pos;pinned];
ls=find_system(scope,'SearchDepth',1,'FindAll','on','LookUnderMasks','all','FollowLinks','off','Type','line');
for h=reshape(ls,1,[])
    if get_param(h,'LineParent')~=-1 || ~isempty(get_param(h,'LineChildren')),continue;end
    points=get_param(h,'Points');
    if size(points,1)<=2 || points(1,2)~=points(end,2) || points(end,1)<=points(1,1),continue;end
    a=points(1,:); b=points(end,:); src=get_param(h,'SrcBlockHandle'); dst=get_param(h,'DstBlockHandle');
    if ~isscalar(src)||~isscalar(dst)||src==-1||dst==-1,continue;end
    blocked=obstacles(:,2)<a(2)&obstacles(:,4)>a(2)&obstacles(:,1)<b(1)&obstacles(:,3)>a(1);
    sr=get_param(src,'Position'); dr=get_param(dst,'Position'); blocked=blocked&~all(obstacles==sr,2)&~all(obstacles==dr,2);
    if ~any(blocked), set_param(h,'Points',[a;b]); end
end
end
