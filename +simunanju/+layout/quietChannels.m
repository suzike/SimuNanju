function [changed,note]=quietChannels(scope,cancelled)
%QUIETCHANNELS Plan joint channel edits on a disposable orthogonal diagram.
% Merge duplicate prefixes and extend an existing T when that avoids crossings.
% Then separate paired runs, using only the bends and crossings already saved.
% Never reparent a branch, replace a line, or use a port approach as a tip.
if nargin<2, cancelled=[]; end
changed=false; note='没有同时满足交叉、折弯和线距限制的走线。';
sys=get_param(scope,'Handle'); roots=get_param(sys,'Lines');
if numel(roots)<2 || numel(roots)>160, return; end
q={'SearchDepth',1,'FindAll','on','LookUnderMasks','all','FollowLinks','off','IncludeCommented','on'};
bs=find_system(sys,q{:},'Type','block'); bs=bs(bs~=sys);
if numel(bs)<2 || numel(bs)>200, return; end
boxes=double(cell2mat(get_param(bs(:),'Position')));
captions=captionBands(bs(:),boxes);
notes=find_system(sys,'SearchDepth',1,'FindAll','on','Type','annotation');
for a=notes(:).'
    if ~strcmp(get_param(a,'AnnotationType'),'note_annotation'), continue; end
    obj=get_param(a,'Object'); p=double(obj.Position(:).');
    if numel(p)==4 && all(p(3:4)>p(1:2)), boxes(end+1,:)=p; end %#ok<AGROW>
end
h=reshape([roots.Handle],[],1); net=(1:numel(h)).'; parent=zeros(size(h));
i=1;
while i<=numel(h)
    c=get_param(h(i),'LineChildren'); c=c(c>0);
    if ~isempty(c)
        ids=numel(h)+(1:numel(c)); h(ids,1)=c(:); net(ids,1)=net(i); parent(ids,1)=i;
    end
    if numel(h)>320, return; end
    i=i+1;
end
old=get_param(h,'Points'); plan=old(:);
if any(cellfun(@(p)size(p,1)<2,plan)), return; end
parts=cellfun(@legs,plan,'UniformOutput',false); scene=vertcat(parts{:});
if size(scene,1)>1000 || any(scene(:,1)~=scene(:,3) & scene(:,2)~=scene(:,4)), return; end
leaf=~ismember((1:numel(h)).',parent);
% Positive balances are measured on physical segments, not route estimates.
balance=[0 0 0 0]; % crossings, too-close length, bends, length
for r=1:numel(roots)
    if ~isempty(cancelled) && cancelled(),return;end
    kids=find(parent==r);
    if numel(kids)~=2 || ~all(leaf(kids)), continue; end
    ids=[r;kids]; p=plan(ids); best=sharePrefix(p);
    if isempty(best), continue; end
    other=vertcat(parts{net~=r});
    % Do not turn an interior crossing into an uncounted foreign T contact.
    [~,~,touch]=orthogonalConflicts(legs(best{1}),other);
    if touch,continue;end
    a=measure(p,other); b=measure(best,other);
    if any(b>a) || b(4)>=a(4), continue; end
    plan(ids)=best; parts(ids)=cellfun(@legs,best,'UniformOutput',false);
    balance=balance+a-b;
end
% A T junction can continue past its short arm to an outer free row. The
% long arm no longer needs to cross all the returns in the inner channel.
for r=1:numel(roots)
    if ~isempty(cancelled) && cancelled(),return;end
    kids=find(parent==r);
    if numel(kids)~=2 || ~all(leaf(kids)),continue;end
    ids=[r;kids]; p=plan(ids); other=vertcat(parts{net~=r});
    [best,saved]=extendTrunk(p,boxes,other);
    if isempty(best),continue;end
    plan(ids)=best; parts(ids)=cellfun(@legs,best,'UniformOutput',false);
    balance=balance+saved;
end
for pass=1:2
    if pass==2
        [plan,parts,balance]=separatePairs(plan,parts,leaf & parent==0,boxes,balance,cancelled);
    end
    for k=reshape(find(leaf),1,[])
        if ~isempty(cancelled) && cancelled(),return;end
        p=compact(plan{k}); if size(p,1)<3 || size(p,1)>10,continue;end
        other=vertcat(parts{net~=net(k)});
        base=measure(plan(k),other);
        if base(2)==0 && (pass==2 || base(1)==0),continue;end
        siblings=vertcat(parts{net==net(k) & (1:numel(h)).'~=k});
        canLead=parent(k)==0 && balance(3)>0 && p(1,1)==p(2,1) && p(end,1)<p(1,1);
        if canLead
            sp=get_param(h(k),'SrcPortHandle');
            canLead=isscalar(sp) && sp>0 && strcmp(get_param(get_param(sp,'Parent'),'Orientation'),'right');
        end
        opts=alternatives(p,boxes,canLead,captions); best=[]; key=base;
        for j=1:numel(opts)
            v=opts{j};
            if ~clearPath(v,boxes,siblings,other), continue; end
            cost=measure({v},other);
            if cost(3)>base(3)+balance(3) || cost(2)>base(2), continue; end
            if pass==1
                order=[1 2 3 4];
                if cost(1)>base(1) || all(cost(1:2)==base(1:2)),continue;end
            else
                order=[2 1 3 4];
                % Reserve at least one crossing saved. With no spare crossing,
                % spacing may still improve at unchanged crossing count.
                if cost(2)>=base(2) || cost(1)>base(1)+max(0,balance(1)-1),continue;end
            end
            ix=order(find(cost(order)~=key(order),1));
            if ~isempty(ix) && cost(ix)<key(ix),best=v; key=cost;end
        end
        if isempty(best),continue;end
        balance=balance+base-key; plan{k}=best; parts{k}=legs(best);
    end
end
if ~any(balance(1:2)>0) || any(balance(1:3)<0) || (~isempty(cancelled) && cancelled()),return;end
% Parents first: changing a parent may also move an unchanged child tip.
for k=1:numel(h)
    if ~isequal(get_param(h(k),'Points'),plan{k}),set_param(h(k),'Points',plan{k});end
end
actual=get_param(h,'Points');
if ~isequal(actual(:),plan)
    note='通道写入后折点发生变化，已丢弃临时副本。'; return
end
changed=true;note=sprintf('通道优化：减少 %d 个交叉、%.1f px 过近线长、%d 个折弯',balance(1:3));
end

function out=sharePrefix(paths)
% Move a binary junction along a common initial ray. The union of all segments
% is unchanged. Each child keeps its own stored destination and metadata.
out={}; root=compact(paths{1}); a=compact(paths{2}); b=compact(paths{3});
if size(a,1)<2 || size(b,1)<2 || ~isequal(root(end,:),a(1,:)) || ~isequal(a(1,:),b(1,:)),return;end
u=a(2,:)-a(1,:); v=b(2,:)-b(1,:);
if ~isequal(sign(u),sign(v)),return;end
if size(root,1)>1 && dot(u,root(end,:)-root(end-1,:))<0,return;end
q=a(1,:)+sign(u)*min(sum(abs(u)),sum(abs(v)));
a=compact([q;a(2:end,:)]); b=compact([q;b(2:end,:)]);
if size(a,1)<2 || size(b,1)<2,return;end
out={compact([root;q]);a;b};
end

function [best,saved]=extendTrunk(p,boxes,other)
% Eastbound T with a short L-shaped tap and a long dogleg. Continue the
% vertical tap toward a free row beyond the obstacles between the two ends.
best={}; saved=zeros(1,4); a=cellfun(@compact,p,'UniformOutput',false);
counts=cellfun(@(v)size(v,1),a);
if counts(1)~=2 || ~isequal(sort(counts(2:3)),[3;6]),return;end
j=find(counts==3); k=find(counts==6); stem=a{1}; tap=a{j}; arm=a{k};
if ~isequal(stem(2,:),tap(1,:)) || ~isequal(stem(2,:),arm(1,:)) || ...
        stem(2,1)<=stem(1,1) || stem(2,2)~=stem(1,2) || tap(2,1)~=tap(1,1) || ...
        tap(3,1)<=tap(2,1) || arm(2,1)<=arm(1,1) || arm(end,1)<=arm(end-1,1)
    return
end
base=measure(p,other); if base(1)<2,return;end
pin=tap(2,:); dst=arm(end,:); dir=sign(pin(2)-tap(1,2));
if dst(1)<=tap(3,1)+16 || (dst(2)-pin(2))*dir>=0,return;end
inside=boxes(boxes(:,1)<dst(1) & boxes(:,3)>pin(1),:);
if dir<0, edge=min([pin(2);inside(:,2)]); else, edge=max([pin(2);inside(:,4)]); end
q=a; q{1}=[stem;pin]; q{j}=tap(2:3,:); key=base;
% Do not hide a foreign crossing on the newly introduced junction.
[~,~,touch]=orthogonalConflicts([legs(q{1});legs(q{j})],other); if touch,return;end
siblings=[legs(q{1});legs(q{j})];
for row=edge+dir*[8 16]
    for x=unique([dst(1)-8 dst(1)-16 arm(end-1,1)],'stable')
        if x<=tap(3,1)+6,continue;end
        q{k}=[pin;pin(1) row;x row;x dst(2);dst];
        if ~clearPath(q{k},boxes,siblings,other),continue;end
        cost=measure(q,other);
        if cost(1)>=base(1) || any(cost(2:3)>base(2:3)) || cost(4)>1.3*base(4),continue;end
        if cost(1)<key(1) || (cost(1)==key(1) && cost(4)<key(4))
            best=q; key=cost; saved=base-key;
        end
    end
end
end

function [plan,parts,balance]=separatePairs(plan,parts,single,boxes,balance,cancelled)
% For two independent wires sharing a column, neither single-wire move need
% be legal. Score each against the fixed scene once, then add the mutual
% interaction exactly once. Bound the search even in a dense channel bank.
ids=find(single); paths=cellfun(@compact,plan(ids),'UniformOutput',false);
eligible=cellfun(@(p)size(p,1)>=4 && size(p,1)<=5 && p(1,2)==p(2,2) && ...
    p(2,1)>p(1,1) && p(3,1)==p(2,1) && p(4,1)>p(3,1),paths);
ids=ids(eligible); paths=paths(eligible); if numel(ids)<2,return;end
x=cellfun(@(p)p(2,1),paths); low=cellfun(@(p)min(p(2:3,2)),paths); high=cellfun(@(p)max(p(2:3,2)),paths);
[i,j]=find(triu(abs(x-x.')<5 & min(high,high.')-max(low,low.')>0.5,1));
if isempty(i),return;end
[~,order]=sort(min(high(i),high(j))-max(low(i),low(j)),'descend');
best=[]; pick=[]; gain=[0 0 0 0];
for t=reshape(order(1:min(end,12)),1,[])
    if ~isempty(cancelled) && cancelled(),return;end
    pair=ids([i(t) j(t)]); fixed=parts; fixed(pair)=[]; other=vertcat(fixed{:});
    old=measure(plan(pair),other); [cx,near]=orthogonalConflicts(parts{pair(1)},parts{pair(2)});
    old(1:2)=old(1:2)+[cx,near];
    [a,sa,ea]=laneOptions(paths{i(t)},boxes,other,balance(3));
    [b,sb,eb]=laneOptions(paths{j(t)},boxes,other,balance(3));
    for u=1:numel(a)
        for v=1:numel(b)
            cost=sa(u,:)+sb(v,:);
            if cost(3)>old(3)+balance(3) || cost(1)>old(1)+max(0,balance(1)-1),continue;end
            [cx,near,touch]=orthogonalConflicts(ea{u},eb{v});
            if touch || near>0,continue;end
            cost(1)=cost(1)+cx; saved=old-cost;
            if saved(1)<-max(0,balance(1)-1) || saved(2)<=0,continue;end
            idx=find(saved([2 1 3 4])~=gain([2 1 3 4]),1); priority=[2 1 3 4];
            if ~isempty(idx) && saved(priority(idx))>gain(priority(idx))
                best={a{u};b{v}}; gain=saved; pick=pair;
            end
        end
    end
end
if isempty(best),return;end
plan(pick)=best; parts(pick)=cellfun(@legs,best,'UniformOutput',false); balance=balance+gain;
end

function [list,costs,edges]=laneOptions(p,boxes,other,spare)
% Do not flip the penultimate approach to a top/bottom receiver: the
% short reverse hook can put the existing signal label over its port.
list={}; costs=zeros(0,4); edges={};
margin=8;
if size(p,1)==5,margin=min(64,p(4,1)-p(3,1));end
cols=[p(2,1)+[0 -8 8 -16 16] p(1,1)+8 p(4,1)-margin];
for x=unique(cols,'stable')
    if x<p(1,1)+6 || x>p(4,1)-margin || abs(x-p(2,1))>200,continue;end
    q=p;q(2:3,1)=x; keep(q);
end
if spare<2 || size(p,1)~=4,return;end
s=p(1,:); d=p(end,:); dir=sign(d(2)-s(2));
if abs(s(2)-d(2))<24,return;end
near=boxes(:,3)<=s(1) & boxes(:,3)>=s(1)-12 & boxes(:,2)<=s(2) & boxes(:,4)>=s(2);
if nnz(near)~=1,return;end
% Leave a caption band under/above the symbol and room for a side label.
box=boxes(near,:); if dir>0,row=box(4)+26;else,row=box(2)-26;end
if (d(2)-row)*dir<8,return;end
between=boxes(:,1)<s(1)+8 & boxes(:,3)>s(1)-200 & ...
    boxes(:,2)<max(row,d(2)) & boxes(:,4)>min(row,d(2));
wrap=unique([box(1)-8;boxes(between,1)-8]); wrap=wrap(wrap>=s(1)-160 & wrap<s(1));
for x=reshape(wrap(max(1,end-3):end),1,[])
    keep([s;s(1)+8 s(2);s(1)+8 row;x row;x d(2);d]);
end
    function keep(v)
        if ~clearPath(v,boxes,[],other),return;end
        c=measure({v},other); if c(2)>0,return;end
        list{end+1,1}=v; costs(end+1,:)=c; edges{end+1,1}=legs(v);
    end
end

function bands=captionBands(bs,pos)
% A free strip 8 px below an icon can still run through its caption. Use a
% conservative font-height band for new horizontal runs across that icon.
bands=zeros(0,4); shown=strcmp(get_param(bs,'ShowName'),'on');
loc=get_param(bs,'NameLocation'); names=get_param(bs,'Name'); pts=get_param(bs,'FontSize');
for k=reshape(find(shown),1,[])
    if ~ismember(loc{k},{'top','bottom'}),continue;end
    h=ceil(1.7*max(10,pts{k}))*(1+nnz(names{k}==newline))+3;
    b=pos(k,:);
    if strcmp(loc{k},'top'), b([2 4])=b(2)+[-h 0]; else, b([2 4])=b(4)+[0 h]; end
    bands(end+1,:)=b; %#ok<AGROW>
end
end

function list=alternatives(p,boxes,canLead,captions)
% Swap a single run between adjacent orthogonal legs. Include new slots
% beside a return whose departing leg currently sits on the output pin.
list=cell(0,1); step=[-12 -6 6 12];
for i=2:size(p,1)-2
    axis=find(p(i,:)==p(i+1,:),1); across=3-axis;
    span=sort(p(i:i+1,across));
    same=boxes(:,across)<span(2)+6 & boxes(:,across+2)>span(1)-6;
    vals=[p(i,axis)+step,boxes(same,axis).'-8,boxes(same,axis+2).'+8];
    if axis==2
        bands=captions(captions(:,1)<span(2) & captions(:,3)>span(1),:);
        vals=[vals bands(:,2).'-6 bands(:,4).'+6]; %#ok<AGROW>
        vals(any(vals>bands(:,2) & vals<bands(:,4),1))=[];
    end
    vals=unique(vals);
    [~,idx]=sort(abs(vals-p(i,axis)));
    for val=vals(idx(1:min(14,end)))
        if val==p(i,axis) || abs(val-p(i,axis))>200, continue; end
        z=p; z(i:i+1,axis)=val;
        % The penultimate run carries the signal name into a vertical port.
        % A later sweep must not undo the clearance kept by laneOptions.
        if axis==1 && i==size(p,1)-3 && p(end,1)==p(end-1,1)
            approach=p(end-1,1)-p(end-2,1);
            if sign(approach)*(z(end-1,1)-z(end-2,1))<min(64,abs(approach)),continue;end
        end
        if any(sign(z(2,:)-z(1,:))~=sign(p(2,:)-p(1,:))) || ...
                any(sign(z(end,:)-z(end-1,:))~=sign(p(end,:)-p(end-1,:))),continue;end
        list{end+1,1}=compact(z); %#ok<AGROW>
    end
end
if canLead
    % A return may coincide with a peer at BOTH ends. Moving either vertical
    % alone leaves the other in contact. Validate only the complete dogleg.
    paired=size(p,1)==5 && p(3,1)==p(4,1) && p(4,1)<p(5,1);
    entries=p(3,1);
    if paired, entries=entries+[0 -8 8 -16 16]; end
    for dx=[8 16]
        for x=entries
            z=p; z(1:2,1)=p(1,1)+dx;
            if paired
                if x>p(end,1)-6 || x>=z(2,1), continue; end
                z(3:4,1)=x;
            end
            list{end+1,1}=[p(1,:);z]; %#ok<AGROW>
        end
    end
end
end

function ok=clearPath(p,boxes,siblings,other)
ok=false; e=legs(p);
if size(e,1)<1 || any(abs(p(:))>32760),return;end
lo=min(e(:,1:2),e(:,3:4)); hi=max(e(:,1:2),e(:,3:4));
for i=1:size(e,1)
    if any(all(hi(i,:)>boxes(:,1:2) & lo(i,:)<boxes(:,3:4),2)),return;end
    if i>1 && dot(diff(p(i-1:i,:)),diff(p(i:i+1,:)))<0,return;end
    if i>2 && any(all(hi(i,:)>=lo(1:i-2,:) & lo(i,:)<=hi(1:i-2,:),2)),return;end
    % A sibling can touch the candidate at the fixed junction only.
    if ~isempty(siblings)
        a=max(lo(i,:),min(siblings(:,1:2),siblings(:,3:4)));
        b=min(hi(i,:),max(siblings(:,1:2),siblings(:,3:4)));
        if any(all(b>=a,2) & (i~=1 | any(a~=p(1,:) | b~=p(1,:),2))),return;end
    end
end
% A contact hidden on an elbow or a collinear run is not a crossing saving.
[~,~,touch]=orthogonalConflicts(e,other);
ok=~touch;
end

function c=measure(paths,other)
e=cellfun(@legs,paths,'UniformOutput',false); e=vertcat(e{:});
[x,close]=orthogonalConflicts(e,other); bends=0;
for k=1:numel(paths)
    p=compact(paths{k}); bends=bends+max(0,size(p,1)-2);
end
c=[x close bends sum(sum(abs(e(:,3:4)-e(:,1:2))))];
end

function e=legs(p)
e=[p(1:end-1,:) p(2:end,:)]; e=e(any(diff(p,1,1)~=0,2),:);
end

function p=compact(p)
p=p([true;any(diff(p,1,1)~=0,2)],:); d=sign(diff(p,1,1));
p(find(all(d(1:end-1,:)==d(2:end,:),2))+1,:)=[];
end
