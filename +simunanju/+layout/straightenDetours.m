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
    if ~isscalar(s)||~isscalar(d)||s<=0||d<=0,continue;end
    sb=get_param(s,'Parent'); db=get_param(d,'Parent');
    if ~strcmp(get_param(sb,'Orientation'),'right')||~strcmp(get_param(db,'Orientation'),'right'),continue;end
    a=p(1,:); b=p(end,:); if b(1)-a(1)<8,continue;end
    boxes=rect(~strcmp(bs,sb)&~strcmp(bs,db),:); best=[]; bestClear=-inf;
    if a(2)==b(2)
        % Do not let the length threshold hide a short same-row dog-leg.
        % This is the common case after a block is moved by hand by only a few
        % pixels: the shortest legal route is a single horizontal segment.
        if ~hits([a;b],boxes),best=[a;b];end
    else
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
