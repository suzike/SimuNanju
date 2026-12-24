function [changed,note] = separateCloseParallels(scope,isCancelled,minDist)
%SEPARATECLOSEPARALLELS Spread near-parallel different trees without regressions.
% Tries small perpendicular moves of one maximal parallel run, then measures
% the actual reopened model geometry. Accept only when the close-line length
% strictly falls and hard defects, crossings, bends, length and bounding box
% do not grow. Only Points change; connectivity and block geometry stay fixed.
arguments
    scope
    isCancelled = []
    minDist (1,1) double {mustBeReal,mustBeFinite,mustBePositive} = 5
end
if ~isempty(isCancelled) && ~isa(isCancelled,'function_handle')
    error('simunanju:layout:Cancel','isCancelled must be a function handle or [].');
end
changed=0; note='';
[cur,detail]=simunanju.metrics.layoutMetrics(scope,'MinLineDistance',minDist);
if cur.totalTooSmallLineLineDistance<=0, return; end
tol=0.5;
for sweep=1:48
    if ~isempty(isCancelled) && isCancelled(), break; end
    seg=detail.segments;
    if isempty(seg), break; end
    d=seg(:,3:4)-seg(:,1:2);
    vertical=abs(d(:,1))<=tol & abs(d(:,2))>tol;
    horizontal=abs(d(:,2))<=tol & abs(d(:,1))>tol;
    acceptedNow=false;
    for a=1:size(seg,1)-1
        for b=a+1:size(seg,1)
            if seg(a,5)==seg(b,5), continue; end
            if vertical(a) && vertical(b)
                dist=abs(seg(a,1)-seg(b,1));
                ov=min(max(seg(a,2),seg(a,4)),max(seg(b,2),seg(b,4)))- ...
                    max(min(seg(a,2),seg(a,4)),min(seg(b,2),seg(b,4)));
                axis=1;
            elseif horizontal(a) && horizontal(b)
                dist=abs(seg(a,2)-seg(b,2));
                ov=min(max(seg(a,1),seg(a,3)),max(seg(b,1),seg(b,3)))- ...
                    max(min(seg(a,1),seg(a,3)),min(seg(b,1),seg(b,3)));
                axis=2;
            else
                continue
            end
            if ov<=tol || dist>=minDist, continue; end
            step=max(6,ceil(minDist-dist)+1);
            for row=[a b]
                for delta=[step -step]
                    if ~isempty(isCancelled) && isCancelled(), break; end
                    li=detail.lineIndex(row);
                    h=detail.lines(li);
                    p=double(detail.points{li});
                    before=p;
                    p=shiftSegmentRun(p,seg(row,:),axis,delta,tol);
                    if isequal(p,before), continue; end
                    try
                        set_param(h,'Points',p);
                        cand=simunanju.metrics.layoutMetrics(scope,'MinLineDistance',minDist);
                    catch
                        set_param(h,'Points',before);
                        continue
                    end
                    if noRegression(cur,cand)
                        changed=changed+1; cur=cand;
                        [~,detail]=simunanju.metrics.layoutMetrics(scope,'MinLineDistance',minDist);
                        acceptedNow=true;
                        break
                    end
                    set_param(h,'Points',before);
                end
                if acceptedNow, break; end
            end
            if acceptedNow, break; end
        end
        if acceptedNow, break; end
    end
    if ~acceptedNow, break; end
end
if changed>0
    note=sprintf('分离过近平行线 %d 处，过近线长降至 %.1f', ...
        changed,cur.totalTooSmallLineLineDistance);
else
    note='没有找到不增加交叉或折弯的平行线分离方案。';
end
end

function p=shiftSegmentRun(p,seg,axis,delta,tol)
if axis==1
    fixed=seg(1); varied=[seg(2) seg(4)];
    isDir=abs(p(1:end-1,1)-p(2:end,1))<=tol & ...
        abs(p(1:end-1,2)-p(2:end,2))>tol;
    same=isDir & abs(p(1:end-1,1)-fixed)<=tol;
else
    fixed=seg(2); varied=[seg(1) seg(3)];
    isDir=abs(p(1:end-1,2)-p(2:end,2))<=tol & ...
        abs(p(1:end-1,1)-p(2:end,1))>tol;
    same=isDir & abs(p(1:end-1,2)-fixed)<=tol;
end
lo=min(varied); hi=max(varied);
overlap=false(size(same));
if axis==1, dirAxis=2; else, dirAxis=1; end
for k=find(same).'
    a=p(k,dirAxis); b=p(k+1,dirAxis);
    if min(max(a,b),hi)>max(min(a,b),lo)+tol, overlap(k)=true; end
end
hit=find(overlap,1); if isempty(hit), return; end
first=hit; last=hit;
while first>1 && same(first-1), first=first-1; end
while last<numel(same) && same(last+1), last=last+1; end
% Simulink commonly stores duplicated waypoints at branch/stub corners.
% Move coincident duplicate vertices with the run so the adjacent segment
% does not reverse direction into a hairpin counted as an extra bend.
while first>1 && all(abs(p(first-1,:)-p(first,:))<=tol), first=first-1; end
while last+1<size(p,1) && all(abs(p(last+2,:)-p(last+1,:))<=tol), last=last+1; end
p(first:last+1,axis)=p(first:last+1,axis)+delta;
end

function ok=noRegression(a,b)
ok=false;
hard={'numBlockOverlaps','numLinesCrossingBlocks','numNonOrthogonalSegments', ...
    'numCrossings','numBends'};
for k=1:numel(hard)
    if b.(hard{k})>a.(hard{k}), return; end
end
if b.totalTooSmallLineLineDistance>=a.totalTooSmallLineLineDistance-1e-9, return; end
slack=32*eps(max([1,a.totalLineLength,a.layoutArea]));
if b.totalLineLength>a.totalLineLength+slack || ...
        b.layoutArea>a.layoutArea+slack || ...
        b.layoutWidth>a.layoutWidth || b.layoutHeight>a.layoutHeight
    return
end
if isfinite(a.numSelfCrossingFeedbackLoops)
    if ~isfinite(b.numSelfCrossingFeedbackLoops) || ...
            b.numSelfCrossingFeedbackLoops>a.numSelfCrossingFeedbackLoops
        return
    end
end
if isfield(a,'portBlockChecks') && isfield(b,'portBlockChecks')
    if b.portBlockChecks.numIncorrectX>a.portBlockChecks.numIncorrectX || ...
            b.portBlockChecks.numIncorrectYOrder>a.portBlockChecks.numIncorrectYOrder
        return
    end
end
ok=true;
end
