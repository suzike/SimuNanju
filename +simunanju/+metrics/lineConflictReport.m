function report = lineConflictReport(source, opts)
%LINECONFLICTREPORT Report conflicts between different signal trees.
%
%   report = simunanju.metrics.lineConflictReport(scope)
%   report = simunanju.metrics.lineConflictReport(segments)
%
% A numeric N-by-5 input is interpreted as the segment matrix returned by
% layoutMetrics.  The fifth column identifies the physical signal tree.  A
% model or subsystem input is measured read-only and then analysed.  Shared
% trunks within one tree are excluded from every conflict class.
%
% The report distinguishes proper crossings, collinear overlaps, and parallel
% segments whose projected overlap is closer than MinLineDistance.  Records
% contain segment indices and coordinates only, so the report remains useful
% after a save/reopen and does not expose stale Simulink handles.

arguments
    source
    opts.Tolerance (1,1) double {mustBeReal,mustBeFinite,mustBeNonnegative} = 0.5
    opts.MinLineDistance (1,1) double {mustBeReal,mustBeFinite,mustBePositive} = 5
end

if isnumeric(source) && ismatrix(source) && ~isscalar(source)
    if size(source,2) ~= 5
        error('simunanju:lineConflictReport:segments', ...
            'segments must be a finite N-by-5 matrix.');
    end
    seg = double(source);
else
    [~,detail] = simunanju.metrics.layoutMetrics(source, ...
        'Tolerance',opts.Tolerance,'MinLineDistance',opts.MinLineDistance);
    seg = double(detail.segments);
end
if isempty(seg)
    seg = zeros(0,5);
end
if ~isnumeric(seg) || size(seg,2) ~= 5 || any(~isfinite(seg(:)))
    error('simunanju:lineConflictReport:segments', ...
        'segments must be a finite N-by-5 matrix.');
end
tol = opts.Tolerance; minDist = opts.MinLineDistance;

crossings = crossingRecords(seg,tol);
[overlaps,near] = parallelRecords(seg,tol,minDist);
report = struct();
report.schemaVersion = 1;
report.measured = true;
report.tolerance = tol;
report.minLineDistance = minDist;
report.segmentCount = size(seg,1);
report.numCrossings = numel(crossings);
report.numCollinearOverlaps = numel(overlaps);
report.totalCollinearOverlapLength = sumField(overlaps,'overlapLength');
report.numNearParallelPairs = numel(near);
report.totalNearParallelOverlapLength = sumField(near,'overlapLength');
report.crossings = crossings;
report.collinearOverlaps = overlaps;
report.nearParallel = near;
end

function rows = crossingRecords(seg,tol)
rows = emptyCrossings();
if isempty(seg), return; end
d = seg(:,3:4)-seg(:,1:2);
lo = min(seg(:,1:2),seg(:,3:4)); hi = max(seg(:,1:2),seg(:,3:4));
[~,order] = sort(lo(:,1));
margin = tol ./ max(hypot(d(:,1),d(:,2)),eps);
active = zeros(0,1); count = 0;
for k = 1:numel(order)
    i = order(k);
    active = reshape(active(hi(active,1) >= lo(i,1)),[],1);
    j = reshape(active(seg(active,5) ~= seg(i,5) & ...
        hi(active,2) >= lo(i,2) & lo(active,2) <= hi(i,2)),[],1);
    if isempty(j), active = [active(:);i]; continue; end
    den = cross2(d(i,:),d(j,:));
    use = den ~= 0; j = j(use); den = den(use);
    if isempty(j), active = [active(:);i]; continue; end
    q = seg(j,1:2)-seg(i,1:2);
    t = cross2(q,d(j,:))./den; u = cross2(q,d(i,:))./den;
    hit = t > margin(i) & t < 1-margin(i) & u > margin(j) & u < 1-margin(j);
    hitIds = j(hit);
    for n = reshape(hitIds,1,[])
        count = count+1;
        xy = seg(i,1:2) + t(j==n,:).*d(i,:);
        rows(count) = struct('firstSegment',i,'secondSegment',n, ...
            'firstTree',seg(i,5),'secondTree',seg(n,5), ...
            'xy',reshape(xy,1,2)); %#ok<AGROW>
    end
    active = [active(:);i];
end
end

function [overlaps,near] = parallelRecords(seg,tol,minDist)
overlaps = emptyParallel(); near = emptyParallel();
if isempty(seg), return; end
d = seg(:,3:4)-seg(:,1:2);
horizontal = abs(d(:,2)) <= tol & abs(d(:,1)) > tol;
vertical = abs(d(:,1)) <= tol & abs(d(:,2)) > tol;
[overlaps,near] = scanOrientation(seg,horizontal,1,tol,minDist,overlaps,near);
[overlaps,near] = scanOrientation(seg,vertical,2,tol,minDist,overlaps,near);
end

function [overlaps,near] = scanOrientation(seg,mask,axis,tol,minDist,overlaps,near)
ids = find(mask);
if numel(ids)<2, return; end
if axis==1
    coord = seg(ids,2); starts = min(seg(ids,1),seg(ids,3)); ends = max(seg(ids,1),seg(ids,3));
else
    coord = seg(ids,1); starts = min(seg(ids,2),seg(ids,4)); ends = max(seg(ids,2),seg(ids,4));
end
[~,ord] = sort(coord); ids=ids(ord); coord=coord(ord); starts=starts(ord); ends=ends(ord);
for a=1:numel(ids)-1
    i=ids(a);
    for b=a+1:numel(ids)
        j=ids(b); distance=abs(coord(b)-coord(a));
        if distance >= minDist, break; end
        if seg(i,5)==seg(j,5), continue; end
        overlap=min(ends(a),ends(b))-max(starts(a),starts(b));
        if overlap <= tol, continue; end
        if distance <= tol
            rec=parallelRecord(i,j,seg,axis,distance,overlap);
            overlaps(end+1)=rec; %#ok<AGROW>
        else
            rec=parallelRecord(i,j,seg,axis,distance,overlap);
            near(end+1)=rec; %#ok<AGROW>
        end
    end
end
end

function rec=parallelRecord(i,j,seg,axis,distance,overlap)
if axis==1
    lo=max(min(seg(i,1),seg(i,3)),min(seg(j,1),seg(j,3)));
    hi=min(max(seg(i,1),seg(i,3)),max(seg(j,1),seg(j,3)));
    span=[lo hi]; orientation='horizontal';
else
    lo=max(min(seg(i,2),seg(i,4)),min(seg(j,2),seg(j,4)));
    hi=min(max(seg(i,2),seg(i,4)),max(seg(j,2),seg(j,4)));
    span=[lo hi]; orientation='vertical';
end
rec=struct('firstSegment',i,'secondSegment',j,'firstTree',seg(i,5), ...
    'secondTree',seg(j,5),'orientation',orientation,'distance',distance, ...
    'overlapLength',overlap,'overlapSpan',span);
end

function rows=emptyCrossings()
rows=repmat(struct('firstSegment',0,'secondSegment',0,'firstTree',0, ...
    'secondTree',0,'xy',[0 0]),0,1);
end

function rows=emptyParallel()
rows=repmat(struct('firstSegment',0,'secondSegment',0,'firstTree',0, ...
    'secondTree',0,'orientation','','distance',0,'overlapLength',0, ...
    'overlapSpan',[0 0]),0,1);
end

function value=sumField(rows,name)
if isempty(rows), value=0; return; end
value=sum([rows.(name)]);
end

function z=cross2(u,v)
z=u(:,1).*v(:,2)-u(:,2).*v(:,1);
end
