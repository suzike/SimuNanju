function [changed,note]=routeFanTrunks(scope,names)
%ROUTEFANTRUNKS Make shallow signal trees orthogonal without changing topology.
% Simulink attaches a branch only at its parent line's endpoint, so autorouting
% often draws straight diagonals from that shared point to each destination
% (a fan wedge, or a V inside one channel row). For a root line whose children
% are all leaves with exactly one destination port, replace each child's stored
% points with an orthogonal path that starts at the parent endpoint. For large
% fans the vertical trunk is chosen among block gaps and existing horizontal
% endpoints to minimise real crossings with the rest of the diagram. The line
% objects, labels, tags, descriptions and requirement links are untouched.
% Optional names (relative to scope) restrict work to trees fully inside that
% set, so a selected subarea never edits lines outside the selection.
% Returns the number of changed trees and a short note.
arguments
    scope
    names = strings(0,1)
end
scope=getfullname(get_param(scope,'Handle'));
allowed=strings(0,1);
if ~isempty(names), allowed=string(scope)+"/"+string(names(:)); allowed=allowed(:); end
boxes=zeros(0,4); blocks=find_system(scope,'SearchDepth',1,'FollowLinks','off','LookUnderMasks','all','Type','block');
blocks=blocks(~strcmp(blocks,scope));
for k=1:numel(blocks), boxes(end+1,:)=get_param(blocks{k},'Position'); end %#ok<AGROW>
roots=get_param(scope,'Lines'); changed=0; skipped=0;
% Relocate the smaller large fans first: a later, larger fan can then keep its
% source column when that column is already quiet, avoiding a worse swap.
sizes=zeros(numel(roots),1);
for r=1:numel(roots)
    kids=get_param(roots(r).Handle,'LineChildren'); sizes(r)=nnz(kids>0);
end
[~,ord]=sortrows([sizes<8 sizes]);
roots=roots(ord);
for r=1:numel(roots)
    h=roots(r).Handle; src=get_param(h,'SrcPortHandle');
    if ~isscalar(src)||src<=0, skipped=skipped+1; continue; end
    if ~startsWith(get_param(src,'Parent'),[scope '/']), skipped=skipped+1; continue; end
    rp=get_param(h,'Points'); if size(rp,1)<2, skipped=skipped+1; continue; end
    [dests,~,xs,ys,clean]=inspectTree(h);
    if ~clean||numel(dests)<2||~all(startsWith(dests,[scope '/'])), skipped=skipped+1; continue; end
    if ~isempty(allowed)
        if ~ismember(string(get_param(src,'Parent')),allowed)||~all(ismember(string(dests),allowed))
            skipped=skipped+1; continue;
        end
    end
    sp=get_param(src,'Position'); kids=get_param(h,'LineChildren'); kids=kids(kids>0);
    % Large fans: search for a quiet vertical corridor instead of reusing the
    % source column, which often lies inside another fan's horizontal runs.
    if numel(kids)>=8
        if corridorRebuild(h,sp,xs,ys,boxes,scope)
            changed=changed+1;
        else
            skipped=skipped+1;
        end
        continue
    end
    B=rp(end,:); newRoot=simplifyRoot(rp,boxes);
    paths=cell(numel(kids),1); moved=false;
    for k=1:numel(kids)
        p=get_param(kids(k),'Points'); dest=p(end,:);
        [cand,found]=choosePath(B,dest,boxes);
        if found
            paths{k}=cand;
            if ~isequaln(p,cand), moved=true; end
        end
    end
    if ~moved, skipped=skipped+1; continue; end
    if ~isequaln(newRoot,rp), set_param(h,'Points',newRoot); end
    for k=1:numel(kids)
        if ~isempty(paths{k}), set_param(kids(k),'Points',paths{k}); end
    end
    changed=changed+1;
end
if changed>0
    note=sprintf('正交化 %d 个浅信号树（干线走廊按真实交点数选择，保留标签与树结构）',changed);
else
    note=sprintf('没有需要正交化的浅信号树（检查 %d 个根线段）',skipped);
end
end

function applied=corridorRebuild(h,sp,xs,ys,boxes,scope)
% Try every block-gap and existing horizontal-run endpoint as the trunk x.
% Keep the current geometry unless a candidate strictly reduces crossings.
applied=false; srcX=sp(1); yTop=min(ys); n=numel(xs);
other=otherSegments(scope,h); cur=treeSegments(h);
curCross=countCross(cur,other); curBends=bendsOf(get_param(h,'Points'));
bestKey=[curCross curBends Inf Inf]; best=[];
spanLo=min(sp(2),yTop)-2; spanHi=max(ys)+2;
for xc=candidateXs(srcX,ys,boxes,other,spanLo,spanHi)
    rootPath=[sp; xc sp(2); xc yTop];
    if ~segmentsClear(rootPath,boxes), continue; end
    paths=cell(n,1); segs=pathSegments(rootPath); ok=true;
    for k=1:n
        if xs(k)==xc
            p=[xc yTop; xs(k) ys(k)];
        else
            p=[xc yTop; xc ys(k); xs(k) ys(k)];
        end
        if ~segmentsClear(p,boxes), ok=false; break; end
        paths{k}=p; segs=[segs; pathSegments(p)];
    end
    if ~ok, continue; end
    % Two different signals must never be drawn on top of each other.
    if hasOverlap(segs,other), continue; end
    cr=countCross(segs,other);
    nb=bendsOf(rootPath)+sum(cellfun(@bendsOf,paths));
    key=[cr nb sum(segLength(segs)) abs(xc-srcX)];
    if lexLess(key,bestKey), bestKey=key; best={rootPath,paths}; end
end
if isempty(best)||bestKey(1)>=curCross, return; end
set_param(h,'Points',best{1});
kids=get_param(h,'LineChildren'); kids=kids(kids>0);
for k=1:numel(kids), set_param(kids(k),'Points',best{2}{k}); end
applied=true;
end

function c=candidateXs(srcX,ys,boxes,other,spanLo,spanHi)
c=srcX;
for k=1:size(boxes,1)
    c(end+1)=boxes(k,1)-2; c(end+1)=boxes(k,3)+2; %#ok<AGROW>
end
lo=min(ys)-20; hi=max(ys)+20;
hz=other(other(:,2)==other(:,4),:);
for k=1:size(hz,1)
    if hz(k,2)<lo||hz(k,2)>hi, continue; end
    c=[c hz(k,1)-2 hz(k,1)+2 hz(k,3)-2 hz(k,3)+2];
end
c=unique(round(c(:).'));
c=c(c>min(boxes(:,1))-40 & c<max(boxes(:,3))+40);
keep=false(size(c));
for k=1:numel(c)
    keep(k)=segmentClear([c(k) spanLo],[c(k) spanHi],boxes);
end
c=c(keep);
end

function other=otherSegments(scope,exclude)
other=zeros(0,4);
ls=find_system(scope,'SearchDepth',1,'FindAll','on','Type','line');
for k=1:numel(ls)
    root=ls(k); while get_param(root,'LineParent')~=-1, root=get_param(root,'LineParent'); end
    if root==exclude, continue; end
    other=[other; pathSegments(get_param(ls(k),'Points'))];
end
end

function segs=treeSegments(h)
segs=zeros(0,4); todo=h;
while ~isempty(todo)
    x=todo(1); todo(1)=[];
    segs=[segs; pathSegments(get_param(x,'Points'))];
    kids=get_param(x,'LineChildren'); todo=[todo(:);kids(kids>0)];
end
end

function segs=pathSegments(p)
segs=[p(1:end-1,:) p(2:end,:)];
end

function tf=hasOverlap(a,b)
% Reject a candidate that runs on top of another signal within 2 px.
tf=false;
va=a(a(:,1)==a(:,3),:); vb=b(b(:,1)==b(:,3),:);
if ~isempty(va)&&~isempty(vb)
    dx=abs(va(:,1)-vb(:,1).')<=2;
    lo=max(min(va(:,2),va(:,4)),min(vb(:,2),vb(:,4)).');
    hi=min(max(va(:,2),va(:,4)),max(vb(:,2),vb(:,4)).');
    if any(dx(:)&(hi(:)-lo(:))>2), tf=true; return; end
end
ha=a(a(:,2)==a(:,4),:); hb=b(b(:,2)==b(:,4),:);
if ~isempty(ha)&&~isempty(hb)
    dy=abs(ha(:,2)-hb(:,2).')<=2;
    lo=max(min(ha(:,1),ha(:,3)),min(hb(:,1),hb(:,3)).');
    hi=min(max(ha(:,1),ha(:,3)),max(hb(:,1),hb(:,3)).');
    if any(dy(:)&(hi(:)-lo(:))>2), tf=true; return; end
end
end

function n=countCross(a,b)
% Interior intersections only; collinear overlap and endpoint touches excluded.
n=0; if isempty(a)||isempty(b), return; end
lo1=min(a(:,1:2),a(:,3:4)); hi1=max(a(:,1:2),a(:,3:4));
lo2=min(b(:,1:2),b(:,3:4)); hi2=max(b(:,1:2),b(:,3:4));
ov=hi1(:,1)>=lo2(:,1).' & lo1(:,1)<=hi2(:,1).' & hi1(:,2)>=lo2(:,2).' & lo1(:,2)<=hi2(:,2).';
if ~any(ov(:)), return; end
da=a(:,3:4)-a(:,1:2); db=b(:,3:4)-b(:,1:2);
den=da(:,1).*db(:,2).' - da(:,2).*db(:,1).';
qx=b(:,1).'-a(:,1); qy=b(:,2).'-a(:,2);
t=(qx.*db(:,2).' - qy.*db(:,1).')./den;
u=(qx.*da(:,2) - qy.*da(:,1))./den;
n=nnz(ov & den~=0 & t>1e-9 & t<1-1e-9 & u>1e-9 & u<1-1e-9);
end

function n=bendsOf(p)
n=0;
for i=2:size(p,1)-1
    a=p(i,:)-p(i-1,:); b=p(i+1,:)-p(i,:);
    if a(1)*b(2)~=a(2)*b(1) || a(1)*b(1)+a(2)*b(2)<0, n=n+1; end
end
end

function L=segLength(segs)
L=sum(hypot(segs(:,3)-segs(:,1),segs(:,4)-segs(:,2)));
end

function tf=lexLess(a,b)
tf=false; ix=find(a~=b,1); if ~isempty(ix) && a(ix)<b(ix), tf=true; end
end

function [dests,ports,xs,ys,clean]=inspectTree(root)
% Every child must be a leaf with exactly one destination port.
dests={}; ports=[]; xs=[]; ys=[]; clean=true;
kids=get_param(root,'LineChildren'); kids=kids(kids>0);
for k=1:numel(kids)
    if get_param(kids(k),'LineParent')<=0, clean=false; return; end
    if ~isempty(get_param(kids(k),'LineChildren')), clean=false; return; end
    d=get_param(kids(k),'DstPortHandle');
    if numel(d)~=1||d<=0, clean=false; return; end
    p=get_param(kids(k),'Points'); if size(p,1)<2, clean=false; return; end
    dests{end+1}=get_param(d,'Parent'); ports(end+1)=get_param(d,'PortNumber'); %#ok<AGROW>
    xs(end+1)=p(end,1); ys(end+1)=p(end,2); %#ok<AGROW>
end
end

function [path,found]=choosePath(B,dest,boxes)
% Simulink wants a horizontal final approach: keep a >=10 px stub at the
% destination row, so the last segment lands on the stored endpoint.
found=false; path=[];
if isequal(B,dest), path=[B;dest]; found=true; return; end
stub=12;
if B(2)==dest(2)
    path=[B;dest]; if segmentsClear(path,boxes), found=true; return; end
end
% Vertical at the branch point, then straight into the port: one bend, and the
% usual shape of a clean fan; keep it when it clears every block.
c0=[B; B(1) dest(2); dest];
if segmentsClear(c0,boxes), path=c0; found=true; return; end
% Horizontal at the current row, then vertical left of the port, then the stub.
c1=[B; dest(1)-stub B(2); dest(1)-stub dest(2); dest];
if segmentsClear(c1,boxes), path=c1; found=true; return; end
% Vertical at the branch point, then horizontal at the destination row.
c2=[B; B(1) dest(2); dest(1)-stub dest(2); dest];
if segmentsClear(c2,boxes), path=c2; found=true; return; end
% One detour lane just below the local row, then across and into the stub.
band=[min(B(2),dest(2)) max(B(2),dest(2))];
below=boxes(boxes(:,4)<band(1) & boxes(:,4)>band(1)-90,[2 4]);
above=boxes(boxes(:,2)>band(2) & boxes(:,2)<band(2)+90,[2 4]);
lanes=[max([below(:,2);-Inf])+10; min([above(:,1);Inf])-10];
for lane=lanes.'
    if ~isfinite(lane), continue; end
    c3=[B; B(1) lane; dest(1)-stub lane; dest(1)-stub dest(2); dest];
    if segmentsClear(c3,boxes), path=c3; found=true; return; end
end
end

function ok=segmentsClear(p,boxes)
ok=true;
for i=1:size(p,1)-1, if ~segmentClear(p(i,:),p(i+1,:),boxes), ok=false; return; end; end
end

function ok=segmentClear(a,b,boxes)
lo=min(a,b); hi=max(a,b);
if a(1)==b(1)
    ok=~any(boxes(:,1)+1<a(1) & boxes(:,3)-1>a(1) & boxes(:,2)<hi(2)-1 & boxes(:,4)>lo(2)+1);
elseif a(2)==b(2)
    ok=~any(boxes(:,2)+1<a(2) & boxes(:,4)-1>a(2) & boxes(:,1)<hi(1)-1 & boxes(:,3)>lo(1)+1);
else
    ok=false;
end
end

function p=simplifyRoot(p,boxes)
% Keep the same endpoint but replace a jogged root with a single clear L.
S=p(1,:); B=p(end,:); best=p; bestBends=bendsOf(p);
cands={};
if S(1)==B(1)||S(2)==B(2), cands{end+1}=[S;B]; end
cands{end+1}=[S; S(1) B(2); B];
cands{end+1}=[S; B(1) S(2); B];
for k=1:numel(cands)
    c=cands{k};
    if bendsOf(c)<bestBends && segmentsClear(c,boxes), best=c; bestBends=bendsOf(c); end
end
p=best;
end
