function changed=straightenDetours(scope)
%STRAIGHTENDETOURS Shorten unbranched forward signal paths on a disposable copy.
% Leave every branch tree intact. Use the actual wire tips (not the port API's
% approach point, which is offset in R2023b). Keep both tips and their directions.
bs=find_system(scope,'SearchDepth',1,'IncludeCommented','on','Type','block','Parent',scope);
rect=cell2mat(cellfun(@(b)get_param(b,'Position'),bs(:),'UniformOutput',false));
ls=get_param(scope,'Lines'); changed=0;
for i=1:numel(ls)
    h=ls(i).Handle; if ~isempty(get_param(h,'LineChildren')),continue;end
    p=get_param(h,'Points'); if size(p,1)<3,continue;end
    p=p([true;any(diff(p,1,1)~=0,2)],:);
    if size(p,1)<3,continue;end
    s=get_param(h,'SrcPortHandle'); d=get_param(h,'DstPortHandle');
    if isempty(s)||any(s<=0)
        root=h; while true
            parent=get_param(root,'LineParent');
            if isempty(parent)||parent==-1, break; end
            root=parent;
        end
        s=get_param(root,'SrcPortHandle');
    end
    if isempty(s)||~isscalar(s)||s<=0,continue;end
    d=d(d>0);
    if ~isscalar(d)||d<=0,continue;end
    sb=get_param(s,'Parent'); db=get_param(d,'Parent');
    rightFacing=strcmp(get_param(sb,'Orientation'),'right') && ...
        strcmp(get_param(db,'Orientation'),'right');
    a=p(1,:); b=p(end,:);
    boxes=rect(~strcmp(bs,sb)&~strcmp(bs,db),:); best=[]; bestClear=-inf;
    if abs(a(2)-b(2))<=0.5
        % Do not let the length threshold hide a short same-row dog-leg.
        % This is the common case after a block is moved by hand by only a few
        % pixels: the shortest legal route is a single horizontal segment.
        if ~hits([a;b],boxes),best=[a;b];end
    elseif abs(a(1)-b(1))<=0.5
        % A vertical return/control branch can likewise have a tiny sideways
        % dog-leg around Simulink's port stub. Straighten it when both real
        % wire tips already share x, regardless of their graphical facing.
        if abs(a(2)-b(2))>=8 && ~hits([a;b],boxes)
            % Keep paired waypoints at both tips. Simulink otherwise repairs a
            % bare two-point vertical segment by inserting a port-stub waypoint
            % and turning it into a diagonal.
            best=[a;a;b;b];
        end
    else
        if ~rightFacing || b(1)-a(1)<8, continue; end
        oldLength=sum(hypot(diff(p(:,1)),diff(p(:,2)))); shortest=sum(abs(b-a));
        % Keep the old conservative threshold for non-horizontal detours.
        if oldLength<shortest+25,continue;end
        ys=sort([a(2),b(2)]); intersectY=boxes(boxes(:,2)<=ys(2)+3 & boxes(:,4)>=ys(1)-3,:);
        choices=unique(round([a(1)+12;mean([a(1);b(1)]);b(1)-12;intersectY(:,1)-8;intersectY(:,3)+8]));
        choices=choices(choices>=a(1)+8 & choices<=b(1)-8);
        for x=choices(:).'
            candidate=[a;x a(2);x b(2);b]; if hits(candidate,boxes),continue;end
            % Favor a channel away from the endpoints rather than a tiny dog-leg.
            clearance=min(x-a(1),b(1)-x); if clearance>bestClear,best=candidate;bestClear=clearance;end
        end
    end
    if ~isempty(best) && ~isequal(best,p),set_param(h,'Points',best);changed=changed+1;end
end
end
function yes=hits(p,boxes)
yes=false;
for i=1:size(p,1)-1
    lo=min(p(i,:),p(i+1,:)); hi=max(p(i,:),p(i+1,:));
    if any(hi(1)>boxes(:,1)-3 & lo(1)<boxes(:,3)+3 & hi(2)>boxes(:,2)-3 & lo(2)<boxes(:,4)+3),yes=true;return;end
end
end
