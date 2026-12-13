function [changed,note]=jointTerminals(scope,cancelled)
%JOINTTERMINALS Jointly place free one-pin blocks and route their incident limbs.
% Whole-layer Auto trial only. All search is numeric. Keep junctions, owners,
% interface blocks, other symbols and all unrelated polylines exactly fixed.
if nargin<2, cancelled=[]; end
changed=false; note='没有找到能减少实际交叉且不增加折弯和线距缺陷的端点排布。';
scope=getfullname(get_param(scope,'Handle'));
query={'SearchDepth',1,'FindAll','on','LookUnderMasks','none','FollowLinks','off', ...
       'IncludeCommented','on','Parent',scope};
bs=find_system(scope,query{:},'Type','block'); bs=bs(:);
if numel(bs)<3 || numel(bs)>120,return;end
[base,d]=simunanju.metrics.layoutMetrics(scope);
if base.numCrossings==0 || base.numBlockOverlaps || base.numLinesCrossingBlocks || ...
        base.numNonOrthogonalSegments || ~isfinite(base.numSelfCrossingFeedbackLoops) || ...
        numel(d.lines)>240 || size(d.segments,1)>800
    return
end
if any(d.segments(:,1)~=d.segments(:,3) & d.segments(:,2)~=d.segments(:,4)),return;end
hot=unique(d.lineIndex(d.pairs(:)));
rect=double(cell2mat(get_param(bs,'Position'))); original=rect;
[labels,visible]=captionBoxes(bs,rect,bdroot(scope));
notes=zeros(0,4);
for h=reshape(find_system(scope,query{:},'Type','annotation'),1,[])
    if ~strcmp(get_param(h,'AnnotationType'),'note_annotation'),return;end
    obj=get_param(h,'Object'); p=double(obj.Position(:).');
    if numel(p)~=4 || any(p(3:4)<=p(1:2)),return;end
    notes(end+1,:)=p; %#ok<AGROW>
end
points=d.points; parts=cellfun(@legs,points,'UniformOutput',false);
lo=min([rect(:,1:2);d.segments(:,1:2);d.segments(:,3:4)],[],1);
hi=max([rect(:,3:4);d.segments(:,1:2);d.segments(:,3:4)],[],1);
terms=terminals(bs,d,hot); if isempty(terms),return;end
% Neighbouring terminal rows on one peer can block each other. Try a pair
% even when neither terminal can take the other's vacant row on its own.
used=false(size(terms)); gain=[0 0 0 0]; trials=0;
for i=reshape(find([terms.hot]),1,[])
    if used(i),continue;end
    if ~isempty(cancelled) && cancelled(),return;end
    peers=find(~used & [terms.anchor]==terms(i).anchor & [terms.sign]==terms(i).sign);
    % Two sink limbs of the same net are not competing signals. Never
    % count their common junction as either an obstacle or a crossing gain.
    peers(d.tree([terms(peers).wire])==d.tree(terms(i).wire))=[];
    [~,ix]=sort(abs([terms(peers).row]-terms(i).row));
    best=[]; bestGain=[0 0 0 0]; pick=[];
    for j=[0 peers(ix(1:min(end,3)))]
        if trials>=24,break;end
        trials=trials+1;
        ids=i; if j,ids=[i j];end
        group=terms(ids); block=[group.block]; wire=[group.wire];
        mask=true(size(bs));mask(block)=false;
        boxes=[rect(mask,:);labels(mask & visible,:);notes];
        fixed=parts; fixed(wire)=[]; scene=vertcat(fixed{:});
        opts=cell(1,numel(group));
        for k=1:numel(group)
            a=group(k); w=a.wire; b=a.block;
            sibling=vertcat(parts{d.tree==d.tree(w) & (1:numel(d.lines)).'~=w});
            outside=vertcat(parts{d.tree~=d.tree(w) & ~ismember((1:numel(d.lines)).',wire)});
            opts{k}=choices(a,points{w},rect(b,:),labels(b,:),visible(b),boxes,scene,sibling,outside,lo,hi);
        end
        [solution,saved]=choose(opts);
        if ~isempty(solution) && better(saved,bestGain)
            best=solution;bestGain=saved;pick=ids;
        end
    end
    if isempty(best),continue;end
    for k=1:numel(pick)
        t=terms(pick(k)); b=t.block; w=t.wire;
        delta=best(k).rect-rect(b,:); rect(b,:)=best(k).rect; labels(b,:)=labels(b,:)+delta;
        points{w}=best(k).path; parts{w}=best(k).edges;
    end
    used(pick)=true;gain=gain+bestGain;
end
moved=find(any(rect~=original,2));
if isempty(moved) || gain(1)<=0 || (~isempty(cancelled) && cancelled()),return;end
% Move only on the disposable copy. Do not let incidental changes to siblings
% or a replaced line handle slip into the accepted result.
for k=moved.',set_param(bs(k),'Position',rect(k,:));end
if ~isequal(double(cell2mat(get_param(bs,'Position'))),rect)
    note='端点块位置被编辑器调整，丢弃副本。';return
end
for k=reshape(find(~cellfun(@isequal,d.points,points)),1,[])
    p=get_param(d.lines(k),'Points'); expected=points{k};
    if ~isequal(p([1 end],:),expected([1 end],:)),note='端点或分叉点已改变，丢弃副本。';return;end
    set_param(d.lines(k),'Points',expected);
end
if ~isequal(get_param(d.lines,'Points'),points)
    note='未能逐段复现端点走线，丢弃副本。';return
end
changed=true;note=sprintf('联合调整 %d 个端点块；规划减少 %d 个交叉、%d 个折弯。',numel(moved),gain(1),gain(3));
end

function terms=terminals(bs,d,hot)
terms=struct('block',{},'wire',{},'anchor',{},'row',{},'sign',{},'hot',{},'branch',{});
types=get_param(bs,'BlockType'); src=ismember(types,{'Constant','Ground','Sin','Step','SignalGenerator','From'});
sink=ismember(types,{'Terminator','Scope','Display','ToWorkspace'});
for i=reshape(find(src|sink),1,[])
    b=bs(i); ph=get_param(b,'PortHandles');
    if sum(structfun(@numel,ph))~=1 || ~strcmp(get_param(b,'Commented'),'off') || ...
            ~isempty(get_param(b,'MoveFcn')) || ~isempty(get_param(b,'AttributesFormatString')) || ...
            ~strcmp(get_param(b,'StaticLinkStatus'),'none') || ~strcmp(get_param(b,'Mask'),'off')
        continue
    end
    if src(i),pin=ph.Outport;else,pin=ph.Inport;end
    if ~isscalar(pin) || pin<=0 || ~isempty(get_param(pin,'ConnectionCallback')),continue;end
    w=find(d.lines==get_param(pin,'Line'),1); if isempty(w),continue;end
    if src(i)
        if w~=d.tree(w) || any(get_param(d.lines(w),'LineChildren')>0),continue;end
        peer=get_param(d.lines(w),'DstPortHandle'); signX=1;
    else
        peer=get_param(d.lines(d.tree(w)),'SrcPortHandle'); signX=-1;
    end
    if ~isscalar(peer) || peer<=0,continue;end
    anchor=get_param(get_param(peer,'Parent'),'Handle');
    if ~ismember(anchor,bs) || anchor==b,continue;end
    p=orient(d.points{w},signX);
    if size(p,1)<2 || p(end,1)-p(1,1)<24,continue;end
    terms(end+1)=struct('block',i,'wire',w,'anchor',anchor,'row',p(end,2), ...
        'sign',signX,'hot',ismember(w,hot),'branch',w~=d.tree(w)); %#ok<AGROW>
end
end

function list=choices(t,path,rect,label,shown,boxes,scene,siblings,outside,lo,hi)
% Reflect sink-side limbs about the y-axis and reverse them, so in either
% case a movable terminal launches toward a fixed point on its right.
s=t.sign; p=orient(path,s); a=p(1,:); z=p(end,:);
e=legs(path); [x,near]=orthogonalConflicts(e,outside);
list=struct('rect',rect,'label',label,'shown',shown,'path',path,'edges',e, ...
    'cost',[x near bends(path) lengthOf(e)]);
if size(p,1)<2 || (x==0 && ~t.hot && size(p,1)==2),return;end
launch=sign(p(2,:)-a); approach=sign(z-p(end-1,:));
if launch(1)<0 || approach(1)<0,return;end
% A pin fixes its incident direction. A vertical tap at a junction can leave
% on the opposite ray instead, provided no sibling uses it (checked below).
flipTap=t.branch && approach(1)==0;
if launch(1)==1 && approach(1)==1
    offsets=[0 -40 40 -70 70];
elseif launch(1)==0 && approach(1)==1
    offsets=-launch(2)*[20 35 55 80];
elseif launch(1)==1 && approach(1)==0
    offsets=-approach(2)*[20 25 40 60 90 125];
    if flipTap, offsets=[offsets -offsets]; end
else
    return
end
clearance=20;
if shown,clearance=max(clearance,ceil((label(3)-label(1)-(rect(3)-rect(1)))/2)+14);end
cols=unique([z(1)-clearance-[0 20 45 75 110 160] a(1)],'stable');
for col=cols
    if col>z(1)-12,continue;end
    for dy=offsets
        u=a+5*round(([col z(2)+dy]-a)/5); shift=[s 1].*(u-a);
        if ~any(shift),continue;end
        r=rect+[shift shift]; l=label+[shift shift];
        if any(r(1:2)<lo) || any(r(3:4)>hi) || any(abs(r)>32760),continue;end
        area=r; if shown,area=[area;l];end %#ok<AGROW>
        if overlaps(area,boxes,7) || hits(scene,area,4),continue;end
        if launch(1)==0
            q=[u;u(1) z(2);z];
        elseif approach(1)==0
            q=[u;z(1) u(2);z];
        elseif u(2)==z(2)
            q=[u;z];
        else
            mid=round((u(1)+z(1))/2);q=[u;mid u(2);mid z(2);z];
        end
        if ~isequal(sign(q(2,:)-u),launch) || (~flipTap && ~isequal(sign(z-q(end-1,:)),approach)),continue;end
        q=orient(q,s); f=legs(q);
        if hits(f,boxes,1) || (shown && hits(f,l,0)) || crossesSibling(f,siblings,path(1,:)),continue;end
        [cx,dist,touch]=orthogonalConflicts(f,outside);
        if touch || dist>near || cx>x+1,continue;end
        list(end+1)=struct('rect',r,'label',l,'shown',shown,'path',q,'edges',f, ...
            'cost',[cx dist bends(q) lengthOf(f)]); %#ok<AGROW>
    end
end
end

function [best,gain]=choose(opts)
best=[];gain=zeros(1,4); left=opts{1};
if numel(opts)==1
    for i=2:numel(left)
        saved=left(1).cost-left(i).cost;
        if saved(1)>0 && all(saved>=0) && better(saved,gain),best=left(i);gain=saved;end
    end
    return
end
right=opts{2}; [x,near]=orthogonalConflicts(left(1).edges,right(1).edges);
base=left(1).cost+right(1).cost+[x near 0 0];
for i=1:numel(left)
    a=left(i);area=a.rect;if a.shown,area=[area;a.label];end %#ok<AGROW>
    for j=1:numel(right)
        b=right(j); saved=base-a.cost-b.cost;
        if saved(1)<=0 || any(saved<0) || ~better(saved,gain),continue;end
        zone=b.rect;if b.shown,zone=[zone;b.label];end %#ok<AGROW>
        if overlaps(area,zone,7) || hits(a.edges,zone,4) || hits(b.edges,area,4),continue;end
        [x,near,touch]=orthogonalConflicts(a.edges,b.edges); saved(1:2)=saved(1:2)-[x near];
        if ~touch && saved(1)>0 && all(saved>=0) && better(saved,gain)
            best=[a b]; gain=saved;
        end
    end
end
end

function yes=crossesSibling(edges,siblings,pin)
yes=false;if isempty(siblings),return;end
lo=min(siblings(:,1:2),siblings(:,3:4));hi=max(siblings(:,1:2),siblings(:,3:4));
for k=1:size(edges,1)
    a=max(lo,min(edges(k,1:2),edges(k,3:4))); b=min(hi,max(edges(k,1:2),edges(k,3:4)));
    if any(all(b>=a,2) & (k~=1 | any(a~=pin | b~=pin,2))),yes=true;return;end
end
end

function yes=overlaps(rect,boxes,pad)
yes=false;
for k=1:size(rect,1)
    if any(all(rect(k,1:2)<boxes(:,3:4)+pad & rect(k,3:4)>boxes(:,1:2)-pad,2)),yes=true;return;end
end
end
function yes=hits(e,boxes,pad)
yes=false; if isempty(e)||isempty(boxes),return;end
lo=min(e(:,1:2),e(:,3:4));hi=max(e(:,1:2),e(:,3:4));
if size(e,1)>size(boxes,1),yes=overlaps(boxes,[lo hi],pad);else,yes=overlaps([lo hi],boxes,pad);end
end
function p=orient(p,s)
if s<0,p=flipud(p);p(:,1)=-p(:,1);end
p=p([true;any(diff(p,1,1)~=0,2)],:);
end
function n=bends(p)
d=sign(diff(p,1,1)); d=d(any(d~=0,2),:); n=nnz(any(diff(d,1,1)~=0,2));
end
function e=legs(p)
i=find(any(diff(p,1,1)~=0,2));e=[p(i,:) p(i+1,:)];
end
function n=lengthOf(e)
n=sum(sum(abs(e(:,1:2)-e(:,3:4))));
end
function yes=better(a,b)
k=find(a~=b,1);yes=~isempty(k)&&a(k)>b(k);
end
