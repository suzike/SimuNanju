function [changed,note]=routeTwoSidedFans(scope,isCancelled)
%ROUTETWOSIDEDFANS Routing-only polish on an isolated, already orthogonal seed.
% Plan against stored Points, not port approaches. The two junctions are
% existing line handles: no leaf can migrate between them. Only the winning
% plan touches Simulink; previewPass verifies it again after a save/reload.
if nargin<2, isCancelled=[]; end
changed=false; note='没有可安全改善的双侧分支。';
sys=get_param(scope,'Handle');
bs=find_system(sys,'SearchDepth',1,'FindAll','on','FollowLinks','off', ...
    'LookUnderMasks','all','IncludeCommented','on','Type','block');
bs=bs(bs~=sys); roots=get_param(sys,'Lines');
if isempty(roots) || numel(bs)<3 || numel(bs)>200, return; end
boxes=double(cell2mat(get_param(bs(:),'Position')));
% A note may occupy a free-looking lane above a block. Areas are frames,
% not solid obstacles; a local detour should not wrap the whole diagram.
notes=zeros(0,4);
ann=find_system(sys,'SearchDepth',1,'FindAll','on','Type','annotation');
for a=ann(:).'
    if ~strcmp(get_param(a,'AnnotationType'),'note_annotation'), continue; end
    obj=get_param(a,'Object'); rect=double(obj.Position(:).');
    if numel(rect)==4 && all(rect(3:4)>rect(1:2)),notes(end+1,:)=rect;end %#ok<AGROW>
end
obstacles=[boxes;notes];
% Breadth-first indices keep all parent writes ahead of their children.
h=reshape([roots.Handle],[],1); net=(1:numel(h)).'; parent=zeros(size(h));
k=1;
while k<=numel(h)
    kids=get_param(h(k),'LineChildren'); kids=kids(kids>0);
    if ~isempty(kids)
        ix=numel(h)+(1:numel(kids)); h(ix,1)=kids(:); parent(ix,1)=k; net(ix,1)=net(k);
    end
    if numel(h)>512, return; end
    k=k+1;
end
if ~any(parent), return; end
old=get_param(h,'Points'); plan=old(:); leaf=~ismember((1:numel(h)).',parent);
if numel(roots)<2 || any(cellfun(@(p)size(p,1)<2,plan)), return; end
legs=cellfun(@segments,plan,'UniformOutput',false); scene=vertcat(legs{:});
if size(scene,1)>2000 || any(scene(:,1)~=scene(:,3) & scene(:,2)~=scene(:,4)), return; end
% One return and two or three forward consumers. A shallow or more deeply
% nested tree can still be polished by the split-column move below.
saved=0; credit=0; mixed=0;
for r=1:numel(roots)
    if ~isempty(isCancelled) && isCancelled(), return; end
    ids=find(net==r); ends=ids(leaf(ids));
    if numel(ends)<2 || numel(ends)>12, continue; end
    src=get_param(h(r),'SrcPortHandle');
    if ~rightPin(src,'outport'), continue; end
    dst=get_param(h(ends),'DstPortHandle');
    if ~all(cellfun(@(d)rightPin(d,'inport'),dst)), continue; end
    start=plan{r}(1,:); tips=cell2mat(cellfun(@(p)p(end,:),plan(ends),'UniformOutput',false));
    if ~any(tips(:,1)<start(1)) || ~any(tips(:,1)>start(1)), continue; end
    other=vertcat(legs{net~=r}); current=score(plan(ids),other);
    if current(1)==0, continue; end
    mixed=mixed+1; best=plan(ids); key=current;
    [~,up]=ismember(parent(ids),ids); [~,term]=ismember(ends,ids);
    % Existing vertical runs can slide together with the adjoining horizontal
    % tips. This also works when a child itself branches again.
    options=slideSplits(best,up,boxes,other);
    if numel(ids)==numel(ends)+2 && nnz(tips(:,1)<start(1))==1
        options=[options; forkPlans(best,up,term,tips,boxes)]; %#ok<AGROW>
    end
    for j=1:numel(options)
        if ~isempty(isCancelled) && isCancelled(), return; end
        q=options{j};
        if ~legal(q,up,obstacles,other), continue; end
        cost=score(q,other);
        if cost(2)>current(2) || cost(1)>current(1), continue; end
        if cost(1)<key(1) || (cost(1)==key(1) && (cost(2)<key(2) || ...
                (cost(2)==key(2) && cost(3)<key(3))))
            best=q; key=cost;
        end
    end
    if key(1)==current(1) && key(2)==current(2), continue; end
    saved=saved+current(1)-key(1); credit=credit+current(2)-key(2);
    plan(ids)=best; legs(ids)=cellfun(@segments,best,'UniformOutput',false);
end
if mixed==0 || saved==0, return; end
% Use at most the bends saved by sharing a trunk to get a crossing return
% around the outside of an input bank, never through a block or a foreign tip.
for r=1:numel(roots)
    if ~isempty(isCancelled) && isCancelled(), return; end
    if ~leaf(r) || credit<2 || plan{r}(end,1)>=plan{r}(1,1), continue; end
    other=vertcat(legs{net~=r}); cur=score(plan(r),other);
    if cur(1)==0, continue; end
    [route,key]=returnDetour(plan{r},obstacles,other,cur,credit);
    if key(1)>=cur(1), continue; end
    plan{r}=route; legs{r}=segments(route);
    credit=credit+cur(2)-key(2); saved=saved+cur(1)-key(1);
end
if ~isempty(isCancelled) && isCancelled(), return; end
for k=reshape(find(~cellfun(@isequal,plan,old(:))),1,[])
    set_param(h(k),'Points',plan{k});
end
actual=get_param(h,'Points');
if ~isequal(actual(:),plan)
    note='写入后的实际折点与计划不符，丢弃临时副本。'; return
end
changed=true; note=sprintf('双侧分支：减少 %d 个交叉、%d 个折弯',saved,credit);
end

function yes=rightPin(p,kind)
yes=isscalar(p) && p>0 && strcmp(get_param(p,'PortType'),kind) && ...
    strcmp(get_param(get_param(p,'Parent'),'Orientation'),'right');
end

function options=slideSplits(p,up,boxes,other)
options=cell(0,1);
for i=reshape(unique(up(up>0)),1,[])
    j=find(up==i); x=p{i}(end,1); y=p{i}(end,2);
    if size(p{i},1)<2 || p{i}(end-1,2)~=y || p{i}(end-1,1)==x, continue; end
    % Move a T-junction, including the first vertical of its side branch.
    next=cell2mat(cellfun(@(v)v(2,:),p(j),'UniformOutput',false));
    v=j(next(:,1)==x & next(:,2)~=y);
    if isempty(v)||any(cellfun(@(t)size(t,1)<3 || t(2,2)~=t(3,2),p(v))), continue; end
    if any(next(:,1)==x & next(:,2)==y), continue; end
    cols=unique([boxes(:,1)-10;boxes(:,3)+10;other(:,1)-10;other(:,3)+10]);
    [~,ord]=sort(abs(cols-x));
    for xc=reshape(cols(ord(1:min(end,24))),1,[])
        if xc==x || (xc-p{i}(end-1,1))*(x-p{i}(end-1,1))<=0, continue; end
        q=p; q{i}(end,1)=xc;
        for b=j.'
            q{b}(1,1)=xc;
            if ismember(b,v), q{b}(2,1)=xc; end
        end
        if all(cellfun(@(a,b)isequal(sign(diff(a)),sign(diff(b))),p(j),q(j)))
            options{end+1,1}=q; %#ok<AGROW>
        end
    end
end
end

function options=forkPlans(p,up,term,d,boxes)
% An eastbound trunk reaches junction A. One arm of A feeds junction B;
% B distributes a westbound return and the receivers on its own side.
options=cell(0,1); s=p{1}(1,:); j=setdiff(2:numel(p),term);
left=find(d(:,1)<s(1)); outer=find(up(term)==1); inner=find(up(term)==j);
if ~ismember(left,inner) || isempty(outer) || numel(outer)>2 || numel(inner)>3, return; end
right=setdiff(inner,left); if isempty(right),return;end
D=d(left,:); east=d(d(:,1)>s(1),1); r=min(east);
cols=[round((s(1)+r)/2);s(1)+12;r-12];
for k=term.', a=p{k}; if size(a,1)>2,cols(end+1,1)=a(2,1);end,end %#ok<AGROW>
cols=unique(cols(cols>s(1)+5 & cols<r-5));
for base=right.'
    y=d(base,2); signY=sign(y-s(2));
    if signY==0 || any(sign(d(outer,2)-s(2))==signY),continue;end
    ret=p{term(left)}; entry=D(1)-12;
    if size(ret,1)>2 && ret(end-1,1)<D(1),entry=ret(end-1,1);end
    for x=cols.'
        A=[x s(2)]; B=[x y]; q=p; q{1}=[s;A]; q{j}=[A;B];
        for k=outer.', q{term(k)}=compact([A;x d(k,2);d(k,:)]); end
        q{term(base)}=[B;d(base,:)];
        extra=setdiff(right,base);
        target=left; last=entry;
        if ~isempty(extra)
            q{term(left)}=compact([B;entry y;entry D(2);D]);
            target=extra; last=d(extra,1)-12;
        end
        T=d(target,:);
        % Keep the outer arm local: objects beyond this arm's span should
        % not force a detour to the far edge of the entire canvas.
        between=boxes(boxes(:,1)<max(x,last) & boxes(:,3)>min(x,last),:);
        if signY>0, edge=max([y;between(:,4)]); else, edge=min([y;between(:,2)]); end
        for outside=edge+signY*[8 16]
            q{term(target)}=compact([B;x outside;last outside;last T(2);T]);
            options{end+1,1}=q; %#ok<AGROW>
        end
    end
end
end

function [best,key]=returnDetour(p,boxes,other,cur,credit)
best=p; key=cur; p=compact(p);
if size(p,1)<5 || p(end-1,1)>=p(end,1) || p(end-1,2)~=p(end,2),return;end
% Preserve the original departure and the last horizontal approach.
a=p(end-3,:); b=p(end-2,:); t=p(end-1,:);
if a(2)~=b(2) || b(1)~=t(1) || a(1)<=b(1) || a(2)==t(2), return; end
side=sign(t(2)-a(2));
% Bypass only the bank whose horizontal signals cross the last vertical.
[~,cut]=contacts([b t],other);
if ~any(cut),return;end
left=min(min(other(cut,[1 3])));
sourceBoxes=boxes(boxes(:,1)<left & boxes(:,3)>=left-16,:);
x=min([left;sourceBoxes(:,1)])-10;
rows=a(2);
if numel(p(:,1))>=5 && p(end-4,1)==a(1)
    nearby=boxes(boxes(:,1)<a(1) & boxes(:,3)>x,:);
    rows=unique([rows;nearby(:,2)-5;nearby(:,4)+5]);
    rows=rows(side*(rows-t(2))<0 & abs(rows-a(2))<=40);
end
for row=rows(:).'
    for step=[10 20 30 40]
        y=t(2)+side*step;
        q=compact([p(1:end-4,:);a(1) row;x row;x y;t(1) y;t;p(end,:)]);
        if ~legal({q},0,boxes,other),continue;end
        c=score({q},other);
        if c(2)<=cur(2)+credit && (c(1)<key(1) || ...
                (c(1)==key(1) && c(1)<cur(1) && c(3)<key(3)))
            best=q; key=c;
        end
    end
end
end

function ok=legal(paths,up,boxes,other)
% No new endpoint touches or collinear overlaps may masquerade as fewer
% crossings. Within a fan only a shared junction or a consecutive bend may meet.
ok=false; seen=zeros(0,4); owner=zeros(0,1);
for k=1:numel(paths)
    q=paths{k}; e=segments(q);
    if isempty(e) || any(abs(q(:))>32760) || any(e(:,1)~=e(:,3) & e(:,2)~=e(:,4)),return;end
    if up(k)>0 && ~isequal(q(1,:),paths{up(k)}(end,:)),return;end
    for i=1:size(e,1)
        a=e(i,1:2); b=e(i,3:4); lo=min(a,b); hi=max(a,b);
        if any(all(hi>boxes(:,1:2) & lo<boxes(:,3:4),2)),return;end
        [meet,cross]=contacts(e(i,:),other);
        if any(meet & ~cross),return;end
        [meet,cross]=contacts(e(i,:),seen);
        if any(cross),return;end
        for j=reshape(find(meet),1,[])
            f=seen(j,:); o=owner(j); left=max(lo,min(f(1:2),f(3:4))); right=min(hi,max(f(1:2),f(3:4)));
            if any(left~=right) || ~isequal(left,a),return;end
            sameTurn=o==k && j==size(seen,1);
            sameJoint=i==1 && (o==up(k) || (up(o)==up(k) && o~=k));
            if ~sameTurn && ~sameJoint,return;end
        end
        seen(end+1,:)=e(i,:);owner(end+1,1)=k; %#ok<AGROW>
    end
end
ok=true;
end

function [meet,cross]=contacts(e,b)
lo=max(min(e(1:2),e(3:4)),min(b(:,1:2),b(:,3:4)));
hi=min(max(e(1:2),e(3:4)),max(b(:,1:2),b(:,3:4)));
meet=all(hi>=lo,2);
% Only axis-aligned paths reach this search. Overlap on both projected axes
% must be interior to both segments (0.5 model units, as in layoutMetrics).
pt=lo; cross=meet & ((e(1)==e(3))~=(b(:,1)==b(:,3))) & ...
    max(abs(pt-e(1:2)),[],2)>0.5 & max(abs(pt-e(3:4)),[],2)>0.5 & ...
    max(abs(pt-b(:,1:2)),[],2)>0.5 & max(abs(pt-b(:,3:4)),[],2)>0.5;
end

function cost=score(paths,other)
cost=[0 0 0];
for i=1:numel(paths)
    p=compact(paths{i}); cost(2)=cost(2)+max(0,size(p,1)-2);
    for j=2:size(p,1)
        [~,hit]=contacts([p(j-1,:) p(j,:)],other);
        cost(1)=cost(1)+nnz(hit); cost(3)=cost(3)+sum(abs(p(j,:)-p(j-1,:)));
    end
end
end

function e=segments(p)
e=[p(1:end-1,:) p(2:end,:)]; e=e(any(diff(p,1,1)~=0,2),:);
end

function p=compact(p)
p=p([true;any(diff(p,1,1)~=0,2)],:); d=sign(diff(p,1,1));
p(find(all(d(1:end-1,:)==d(2:end,:),2))+1,:)=[];
end
