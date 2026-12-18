function [plan,note]=pinRepair(scope,names,mode,limit,cancelled)
%PINREPAIR Plan small, local edits from the CURRENT pin rows. Read only.
% An empty selection at the UI has already been resolved to all eligible names.
% A single selected tag may use its actual attachment as a fixed anchor. Never
% move a junction, its siblings, a peer outside the selection or an interface.
plan=[]; note='未找到有净空且不增加交叉的直连位置。';
scope=getfullname(get_param(scope,'Handle'));
if isempty(names),return;end
[~,v]=simunanju.layout.selectionGuard(scope,names);
bs=v.blocks; h=v.lines; n=numel(bs);
if n<2 || isempty(h),return;end
rect=v.rect; points=v.points; types=get_param(bs,'BlockType');
[labels,shown]=captionBoxes(bs,rect,bdroot(scope));
parts=cellfun(@legs,points,'UniformOutput',false);
% Areas enclose a group, while notes occupy an actual rectangle.
notes=zeros(0,4);
for a=reshape(find_system(scope,'SearchDepth',1,'FindAll','on','Type','annotation'),1,[])
    if strcmp(get_param(a,'AnnotationType'),'note_annotation')
        obj=get_param(a,'Object'); r=double(obj.Position(:).');
        if numel(r)==4 && all(r(3:4)>r(1:2)),notes(end+1,:)=r;end %#ok<AGROW>
    end
end
moved=false(n,1); tags=ismember(types,{'From','Goto'});
% First recover a displaced terminal. Anchor its own wire tip, not the block
% centre. The wrong side of the Switch is not a feasible approach, even if
% it is the shortest translation out of the overlapping rectangle.
for i=reshape(find(v.selected & tags),1,[])
    if stopped(cancelled),return;end
    b=bs(i); pins=get_param(b,'PortHandles'); src=strcmp(types{i},'From');
    if src,pin=pins.Outport;else,pin=pins.Inport;end
    if ~isscalar(pin) || ~safeBlock(b) || ~isempty(get_param(pin,'ConnectionCallback')),continue;end
    w=find(h==get_param(pin,'Line'),1); if isempty(w),continue;end
    p=double(points{w}); if size(p,1)<2,continue;end
    if ~src,p=flipud(p);end
    dir=direction(b); if ~src,dir=-dir;end
    if isempty(dir),continue;end
    split=(src && any(get_param(h(w),'LineChildren')>0)) || (~src && w~=v.tree(w));
    if ~split
        if src,peer=get_param(h(w),'DstPortHandle');else,peer=get_param(h(w),'SrcPortHandle');end
        if ~isscalar(peer) || peer<=0 || ~strcmpi(get_param(peer,'PortType'),pick(src,'inport','outport')),continue;end
        peerBlock=get_param(peer,'Parent');
        if ~strcmp(get_param(b,'Orientation'),get_param(peerBlock,'Orientation')),continue;end
        approach=double(get_param(peer,'Position'));
        if (approach-p(end,:))*[dir(2);-dir(1)]~=0,continue;end
    end
    rest=true(n,1);rest(i)=false;
    boxes=[rect(rest,:);labels(rest & shown,:);notes];
    other=vertcat(zeros(0,4),parts{v.tree~=v.tree(w)});
    siblings=vertcat(zeros(0,4),parts{v.tree==v.tree(w) & h~=h(w)});
    collision=overlaps(rect(i,:),rect(rest,:),0);
    blocked=collision || hits(other,rect(i,:),1) || hits(parts{w},rect,0);
    if ~blocked && size(p,1)<=2 && all(diff(p,1,1)*dir.'>0) && ...
            (p(end,:)-p(1,:))*[dir(2);-dir(1)]==0,continue;end
    % A selected tag can be moved onto an outside peer's FIXED row. Only
    % its own branch changes; the external endpoint remains read-only. This is
    % essential for single-selection repair after a deliberate drag.
    if ~blocked && ~v.internal(v.tree(w)) && size(p,1)<3,continue;end
    z=p(end,:); tip=p(1,:); span=(z-tip)*dir.';
    % Keep the longitudinal coordinate if possible. With overlapping pins
    % also try progressively more distant free slots along the same row.
    gaps=span;
    if blocked,gaps=[30 20 45 60 80 100 120 160 200 250 320 15 10 span];end
    if strcmp(mode,'refine') && collision,gaps=[-5:-5:-50 0 4 6 8 gaps];end
    if strcmp(mode,'refine') && ~collision,gaps=span;end
    for gap=unique(gaps,'stable')
        % A refinement may use a short signed lead when a tag is already
        % inside its peer. The block still stays within the hard 50-pixel shift
        % budget; auto layout keeps the normal ten-pixel lead.
        if strcmp(mode,'refine')
            if gap>=0 && gap<4,continue;end
        elseif gap<10
            continue
        end
        accepted=false;
        for form=1:2
            if form==1
                if gap<0
                    % Signed gap reverses the short lead so the tag can leave
                    % an overlap through the free side of the peer block.
                    aa=z+abs(gap)*dir;
                else
                    aa=z-gap*dir;
                end
                deltas=aa-tip;
                paths={ [aa;z] };
            else
                % If aligning the tag pin to the peer row would exceed the
                % refine budget, move only along the signal axis and route a
                % short dogleg just outside the fixed peer. Try the smallest
                % axis translation that clears the fixed peer block; do not
                % move the Switch or its other ports.
                if ~strcmp(mode,'refine') || ~blocked,continue;end
                axisBudget=50;
                if collision
                    % A displaced tag can also sit on a sibling input wire.
                    % Search a small two-axis lattice so it can clear that row
                    % without moving the fixed Switch. The hard per-axis limit
                    % is still enforced below by withinRefineShift.
                    vals=-axisBudget:5:axisBudget;
                    [xx,yy]=meshgrid(vals,vals);
                    deltas=[xx(:) yy(:)];
                    deltas=deltas(any(deltas,2),:);
                    if abs(dir(1))>=abs(dir(2))
                        rowError=abs(tip(2)+deltas(:,2)-z(2));
                    else
                        rowError=abs(tip(1)+deltas(:,1)-z(1));
                    end
                    [~,ord]=sortrows([rowError sum(abs(deltas),2) abs(deltas(:,1)) abs(deltas(:,2)) deltas]);
                    deltas=deltas(ord,:);
                elseif abs(dir(1))>=abs(dir(2))
                    vals=[-1:-1:-axisBudget 1:axisBudget]; deltas=[vals(:) zeros(numel(vals),1)];
                else
                    vals=[-1:-1:-axisBudget 1:axisBudget]; deltas=[zeros(numel(vals),1) vals(:)];
                end
                paths=cell(1,size(deltas,1));
                for ci=1:size(deltas,1)
                    aa=tip+deltas(ci,:);
                    if dir(1)~=0,bend=[aa(1) z(2)];else,bend=[z(1) aa(2)];end
                    paths{ci}=[aa;bend;z];
                end
            end
            for ci=1:size(deltas,1)
                delta=deltas(ci,:); q=paths{ci}; target=rect(i,:)+[delta delta];
                if ~any(delta) || any(abs(target)>32760),continue;end
                if strcmp(mode,'refine') && ~simunanju.layout.withinRefineShift(v.rect,i,delta,types{i},limit),continue;end
                area=target; lab=labels(i,:)+[delta delta];if shown(i),area=[area;lab];end %#ok<AGROW>
                if overlaps(area,boxes,4) || hits([other;siblings],area,2),continue;end
                if ~src,q=flipud(q);end
                % The final leg is allowed to end exactly on the fixed peer pin.
                % The block clearance was already checked above with a four-pixel
                % pad; using the same pad for the wire would reject a valid pin.
                if hits(legs(q),boxes,0) || ~legal(q,other,siblings,z),continue;end
                if ~blocked && lengthOf(q)>=lengthOf(p),continue;end
                rect(i,:)=target;labels(i,:)=lab;points{w}=q;parts{w}=legs(q);moved(i)=true;
                accepted=true;break
            end
            if accepted,break;end
        end
        if accepted,break;end
    end
end
% A short orthogonal excursion can have four bends yet only 10 px of
% excess length. Test direct visibility independently of any length cutoff.
for w=reshape(find(v.internal(v.tree)),1,[])
    if stopped(cancelled),return;end
    p=double(points{w}); if size(p,1)<3,continue;end
    a=p(1,:);z=p(end,:);d=sign(z-a);
    if nnz(d)~=1 || lengthOf(p)<=sum(abs(z-a))
        if size(p,1)>=5 && w==v.tree(w) && ~any(get_param(h(w),'LineChildren')>0)
            other=vertcat(zeros(0,4),parts{v.tree~=v.tree(w)});
            q=trimSteps(p,[rect;labels(shown,:);notes],other);
            if ~isempty(q),points{w}=q;parts{w}=legs(q);end
        end
        continue
    end
    if w==v.tree(w)
        sp=get_param(h(w),'SrcPortHandle');
        if ~isscalar(sp) || sp<=0 || ~strcmpi(get_param(sp,'PortType'),'outport') || ...
                ~isequal(d,direction(get_param(sp,'Parent'))),continue;end
    end
    if any(get_param(h(w),'LineChildren')>0),continue;end
    dp=get_param(h(w),'DstPortHandle');
    if ~isscalar(dp) || dp<=0 || ~strcmpi(get_param(dp,'PortType'),'inport') || ...
            ~isequal(d,direction(get_param(dp,'Parent'))),continue;end
    q=[a;z]; if hits(legs(q),[rect;labels(shown,:);notes],1),continue;end
    other=vertcat(zeros(0,4),parts{v.tree~=v.tree(w)});
    siblings=vertcat(zeros(0,4),parts{v.tree==v.tree(w) & h~=h(w)});
    if ~legal(q,other,siblings,a),continue;end
    points{w}=q;parts{w}=legs(q);
end
changed=~cellfun(@isequal,points,v.points);
if ~any(changed) && ~any(moved),return;end
plan=struct('blocks',bs(moved),'positions',rect(moved,:),'lines',h(changed),'points',{points(changed)});
note=sprintf('按实际引脚对齐 %d 个标签，拉直 %d 段连线。',nnz(moved),nnz(changed));
end

function best=trimSteps(p,boxes,other)
% Remove a short step by extending one of its parallel neighbours, not by
% changing a port approach or running the router on the entire signal.
best=[];p=p([true;any(diff(p,1,1)~=0,2)],:);delta=diff(p,1,1);
if size(p,1)<5 || size(p,1)>20 || any(all(delta~=0,2)),return;end
if any(all(other(:,1:2)~=other(:,3:4),2)),return;end
[x0,n0]=orthogonalConflicts(legs(p),other);d=sign(delta);
for k=2:size(delta,1)-1
    if sum(abs(delta(k,:)))>12 || ~isequal(d(k-1,:),d(k+1,:)),continue;end
    for j=[k+1 k-1]
        if j==1 || j==size(delta,1),continue;end
        q=p; axis=find(delta(k,:)~=0,1);
        if j==k+1,q(j:j+1,axis)=p(k,axis);else,q(j:j+1,axis)=p(k+1,axis);end
        q=q([true;any(diff(q,1,1)~=0,2)],:);v=sign(diff(q,1,1));
        if any(sum(v(1:end-1,:).*v(2:end,:),2)<0),continue;end
        q(find(all(v(1:end-1,:)==v(2:end,:),2))+1,:)=[];
        if size(q,1)<2 || size(q,1)>size(p,1)-2 || lengthOf(q)>lengthOf(p) || ...
                ~isequal(sign(q(2,:)-q(1,:)),d(1,:)) || ~isequal(sign(q(end,:)-q(end-1,:)),d(end,:)),continue;end
        e=legs(q);
        % The new area is the thin strip swept by the parallel leg. The rest
        % of the path (including any pre-existing contacts) is unchanged.
        strip=p(min(j,k):max(j,k)+1,:);
        swept=[min(strip,[],1) max(strip,[],1)];
        if overlaps(swept,boxes,2) || hits(other,swept,1),continue;end
        [x,near]=orthogonalConflicts(e,other);
        if x<=x0 && near<=n0,best=q;return;end
    end
end
end

function ok=safeBlock(b)
ok=strcmp(get_param(b,'Commented'),'off') && isempty(get_param(b,'MoveFcn')) && ...
    strcmp(get_param(b,'StaticLinkStatus'),'none') && strcmp(get_param(b,'Mask'),'off');
end
function d=direction(b)
dirs=[1 0;-1 0;0 1;0 -1];d=dirs(strcmp(get_param(b,'Orientation'),{'right','left','down','up'}),:);
end
function yes=stopped(f)
yes=~isempty(f) && f();
end
function v=pick(tf,a,b)
if tf,v=a;else,v=b;end
end
function yes=overlaps(r,boxes,pad)
yes=false;
for k=1:size(r,1)
    if any(all(r(k,1:2)<boxes(:,3:4)+pad & r(k,3:4)>boxes(:,1:2)-pad,2)),yes=true;return;end
end
end
function yes=hits(e,boxes,pad)
lo=min(e(:,1:2),e(:,3:4));hi=max(e(:,1:2),e(:,3:4));
if size(e,1)>size(boxes,1),yes=overlaps(boxes,[lo hi],pad);else,yes=overlaps([lo hi],boxes,pad);end
end
function yes=legal(q,other,siblings,tap)
% No foreign T-contacts, new intersections, or parallel runs inside 5 px.
% For diagonal obstacles use their conservative bounding rectangle.
e=legs(q);yes=false;if isempty(e),return;end
if ~isempty(siblings)
    a=max(min(siblings(:,1:2),siblings(:,3:4)),min(q,[],1));
    b=min(max(siblings(:,1:2),siblings(:,3:4)),max(q,[],1));
    if any(all(a<=b,2) & any(a~=tap | b~=tap,2)),return;end
end
slant=all(other(:,1:2)~=other(:,3:4),2);
if hits(other(slant,:),[min(q,[],1) max(q,[],1)],0.5),return;end
[x,near,touch]=orthogonalConflicts(e,other(~slant,:));yes=~touch && x==0 && near==0;
end
function e=legs(p)
k=find(any(diff(p,1,1)~=0,2));e=double([p(k,:) p(k+1,:)]);
end
function len=lengthOf(p)
d=diff(double(p),1,1);len=sum(hypot(d(:,1),d(:,2)));
end
