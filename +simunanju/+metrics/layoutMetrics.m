function [S,detail] = layoutMetrics(sys, opts)
%LAYOUTMETRICS 只读测量当前图层；sys 可以是模型/子系统的路径或句柄。
%   S = simunanju.metrics.layoutMetrics(sys, 'Tolerance', 0.5)
%   IncludeBranches（默认 true）按线树计入每条分支；false 只测根线段。
%   [S,detail] 另返回本次测量的临时几何：pairs 每行是相交的两段在 segments
%   中的行号，xy 是交点。lineIndex 映射到 lines、points；tree 映射线到根线。
%   句柄仅在本次加载中有效；单输出路径不收集交点。
%   numSignalLines 计所测的线句柄，不是源端口数或源-目的连接对数。
%   numBranchPoints / numTripleBranchings 分别计有 >=2 / >=3 个直接子句柄的节点。
%   numCrossings 计不同信号树线段的内部相交，不计端点接触或共线重合。
%   numLinesCrossingBlocks 计进入至少一个块内部的线段，每段只计一次。
%   numLinesNotLeftToRight 是走向提示，不是硬违规。score 越小越好，
%   仅供展示；比较两个布局用 qualityGate，拓扑等价须由调用者另验。

arguments
    sys
    opts.Tolerance (1,1) double {mustBeReal,mustBeFinite,mustBeNonnegative} = 0.5
    opts.IncludeBranches (1,1) logical = true
    opts.MinLineDistance (1,1) double {mustBeReal,mustBeFinite,mustBePositive} = 5
end

tol = opts.Tolerance;
if ~(ischar(sys) && isrow(sys) || isstring(sys) && isscalar(sys) || ...
        isnumeric(sys) && isreal(sys) && isscalar(sys))
    error('simunanju:layoutMetrics:badArg', '需要模型/子系统路径或标量句柄');
end
sysH = get_param(sys, 'Handle');
S.system = getfullname(sysH);
blocks = find_system(sysH, 'SearchDepth', 1, 'FindAll', 'on', ...
    'LookUnderMasks', 'all', 'FollowLinks', 'on', 'IncludeCommented', 'on', ...
    'Type', 'block');
blocks = blocks(:);
blocks(blocks == sysH) = [];  % 子系统自身的 Position 属于外层坐标系
positions = paramCells(blocks, 'Position');
pos = double(vertcat(zeros(0,4), positions{:}));
S.numBlocks = numel(blocks);

[lines, tree, degree, kids] = lineForest(sysH, opts.IncludeBranches);
S.numSignalLines = numel(lines);
S.numBranchPoints = nnz(degree >= 2);
S.numTripleBranchings = nnz(degree >= 3);
points = paramCells(lines, 'Points');
parts = cell(size(lines));
lineLen = zeros(size(lines));
S.numBends = 0;
S.numLinesNotLeftToRight = 0;
S.absSumVerticalLength = 0;
for k = 1:numel(lines)
    p = double(points{k});  % 各句柄有自己长度的 N×2 折线，不能横拼
    if size(p,1) < 2
        parts{k} = zeros(0,5);
        continue
    end
    d = diff(p,1,1);
    lineLen(k) = sum(hypot(d(:,1), d(:,2)));
    vertical = abs(d(:,1)) <= tol;
    S.absSumVerticalLength = S.absSumVerticalLength + abs(sum(d(vertical,2)));
    S.numLinesNotLeftToRight = S.numLinesNotLeftToRight + (p(end,1) < p(1,1)-tol);
    keep = find(any(d ~= 0,2));
    parts{k} = [p(keep,:), p(keep+1,:), repmat(tree(k),numel(keep),1)];

    % 最小转角 >45° 等价于 |叉积| > 点积，包括 U 形转向，且无 ±pi 跳变。
    d = d(any(abs(d) > tol,2),:);
    u = d(1:end-1,:); w = d(2:end,:);
    S.numBends = S.numBends + nnz(abs(cross2(u,w)) > sum(u.*w,2));
end
seg = vertcat(zeros(0,5), parts{:});  % [x1 y1 x2 y2 信号树编号]
d = seg(:,3:4) - seg(:,1:2);
S.numNonOrthogonalSegments = nnz(all(abs(d) > tol,2));
if nargout>1
    [S.numCrossings,pairs]=countCrossings(seg,d,tol);
    i=pairs(:,1); j=pairs(:,2);
    along=cross2(seg(j,1:2)-seg(i,1:2),d(j,:))./cross2(d(i,:),d(j,:));
    xy=seg(i,1:2)+along.*d(i,:);
    lineIndex=repelem((1:numel(lines)).',cellfun(@(e)size(e,1),parts));
    detail=struct('lines',lines,'tree',tree,'points',{points},'segments',seg, ...
        'lineIndex',lineIndex,'pairs',pairs,'xy',xy);
else
    S.numCrossings=countCrossings(seg,d,tol);
end
S.totalLineLength = sum(lineLen);
S.longestLineLength = max([0; lineLen]);
S.lineLengthVariation = 0;
if numel(lineLen) > 1 && S.totalLineLength > 0
    S.lineLengthVariation = std(lineLen) / mean(lineLen);
end
S.uniqueLeftBoundaries  = numCoordinates(pos(:,1),tol);
S.uniqueRightBoundaries = numCoordinates(pos(:,3),tol);
S.uniqueLRBoundaries    = numCoordinates([pos(:,1); pos(:,3)],tol);
S.uniqueVerticalSegmentX = numCoordinates(seg(abs(d(:,1)) <= tol & abs(d(:,2)) > tol,1),tol);
% 分支点离它要喂的端口太远，是“线看着别扭”的主要来源：主干先跑很远再折回来
% 分叉。参考实现的回归阈值是相邻目标端口 80 像素。只统计所有叶目标都超过 80
% 的分支点，即“最近的接收端也很远”。
S.numFarSplitPoints = countFarSplits(lines,points,kids);

[S.numBlockOverlaps, coveredArea] = blockFootprint(pos,tol);
S.numLinesCrossingBlocks = countBlockHits(seg, d, pos, tol);
S.portBlockChecks = checkPortBlocks(blocks, pos, tol);
xy = [pos(:,1:2); pos(:,3:4); seg(:,1:2); seg(:,3:4)];
S.layoutWidth = 0; S.layoutHeight = 0; S.layoutArea = 0;
S.aspectRatio = 0; S.unusedSpaceRatio = 0;
if ~isempty(xy)
    wh = max(max(xy,[],1) - min(xy,[],1), 1);
    S.layoutWidth = wh(1); S.layoutHeight = wh(2); S.layoutArea = prod(wh);
    S.aspectRatio = max(wh)/min(wh);
    if ~isempty(pos)
        S.unusedSpaceRatio = max(0, 1 - coveredArea/S.layoutArea);
    end
end
% 内容内部最高的横向空带。跨层线距和块间距是正常的，几百像素的空行不是。
[S.maxVerticalGap, S.numVerticalGapsAbove40] = verticalGaps(pos,seg,40);
% 逐条信号路径计算的可读性指标。
% 这些字段只测量、不参与 passes；qualityGate 把它们当软指标（可解释的
% 回退提示），避免用一个尚未达标的阈值否决整体更好的候选。
[paths,pathTrees,leaves] = leafPaths(lines,points,kids,tree,tol);
[S.numAntiClockwiseEdges, S.numBulges] = pathShapeDefects(paths,pathTrees,tol);
S.numTopPortClaws = countTopPortClaws(paths,leaves,tol);
[S.numEastWestPortsOffGrid, S.numEastWestPorts] = countOffGridPorts(blocks,tol);
S.numSplitPointsBeyond80 = countSplitBeyond80(lines,points,kids,tol);
S.totalTooSmallLineLineDistance = tooSmallLineLineDistance(seg,tol,opts.MinLineDistance);
S.numStackingStacks = countStackingStacks(lines,points,kids,tree,blocks,tol);
S.numSelfCrossingFeedbackLoops = countSelfCrossingLoops(lines(pathTrees),leaves,paths,blocks,tol);

hard.numNonOrthogonal  = S.numNonOrthogonalSegments;
hard.numOverlaps       = S.numBlockOverlaps;
hard.numCrossingBlocks = S.numLinesCrossingBlocks;
hard.numPortYOrder     = S.portBlockChecks.numIncorrectYOrder;
hard.numPortX          = S.portBlockChecks.numIncorrectX;
hard.numTripleBranch   = S.numTripleBranchings;
fields = fieldnames(hard);
hard.numViolations = 0; hard.violations = {};
for k = 1:numel(fields)
    n = hard.(fields{k});
    hard.numViolations = hard.numViolations + n;
    if n > 0
        hard.violations{end+1} = sprintf('%s=%d',fields{k},n);
    end
end
hard.passes = hard.numViolations == 0;
% 保留旧字段供显示，不让合法反馈回线改变 passes / numViolations / violations。
hard.numNotLeftToRight = S.numLinesNotLeftToRight;
S.hard = hard;
S.unsupported = struct( ...
    'name',   {'numLabelsNotBelowNextToSource'}, ...
    'reason', {'本版没有测量标签相对源端的渲染位置'});
% Explicit measurement contract. Unknown or proxy-only values must be visible
% to callers and release gates instead of being interpreted as zero.
S.measurementStatus = 'partial';
S.unmeasuredReasons = {'rendered label boxes are not measured'; ...
    'feedback self-crossing count may be NaN when cycle enumeration exceeds budget'};
S.measuredRenderedBoxes = false;
S.hasUnmeasuredMetrics = true;
S.score = weightedScore(S);
end

function values = paramCells(handles, name)
% get_param: 单句柄返回原值，多句柄返回 cell；空句柄不发起查询。
values = cell(0,1);
if ~isempty(handles)
    values = get_param(handles(:),name);
    if ~iscell(values), values = {values}; end
    values = values(:);
end
end

function [lines, tree, degree, kids] = lineForest(sys, includeBranches)
% Lines 给出本图层各棵树的根。LineChildren 是直接子线的句柄（不是
% DstPortHandle，也不假设子线句柄在 find_system 的结果中连续或齐全）。
roots = get_param(sys,'Lines');
lines = zeros(0,1);
if ~isempty(roots), lines = reshape([roots.Handle],[],1); end
tree = (1:numel(lines)).';
degree = zeros(size(lines));
kids = cell(size(lines));
if ~includeBranches, return; end
first = 1;
while first <= numel(lines)
    last = numel(lines);
    layer = first:last;
    children = paramCells(lines(layer),'LineChildren');
    for k = 1:numel(children)
        h = children{k}(:);
        children{k} = h(h > 0);  % 叶子的 [] 或无效句柄不是子线
    end
    counts = cellfun(@numel,children);
    degree(layer,1) = counts;
    kids(layer,1) = children;
    next = vertcat(children{:});  % 不等出度，按列拼接；共享干线只访问一次
    if ~isempty(next)
        dest = last+(1:numel(next));
        lines(dest,1) = next;
        tree(dest,1) = reshape(repelem(tree(layer),counts),[],1);
    end
    first = last+1;
end
end

function n = countFarSplits(lines,points,kids)
% Split point farther than 80 px in X from EVERY receiving leaf behind it.
n = 0;
if isempty(lines), return; end
[u,firstIdx] = unique(lines,'stable');
index = dictionary(u,firstIdx);   % containers.Map rejects a one-element cell value set in R2023b
for k = 1:numel(lines)
    ch = kids{k};
    if numel(ch) < 2, continue; end
    p = double(points{k}); if size(p,1) < 2, continue; end
    jx = p(end,1); far = true; pending = ch(:);
    while ~isempty(pending)
        c = pending(end); pending(end) = [];
        if ~isKey(index,c), far=false; break; end
        i = index(c);
        if ~isempty(kids{i})
            pending = [pending(:);kids{i}(:)]; %#ok<AGROW>
        elseif isempty(points{i}) || abs(points{i}(end,1)-jx) <= 80
            far = false; break
        end
    end
    n = n + far;
end
end

function [gap,count] = verticalGaps(pos,seg,threshold)
% Highest uncovered Y band inside the drawn content, and how many exceed the
% chosen threshold (40 px for numVerticalGapsAbove40).
iv = [pos(:,2) pos(:,4)];
if ~isempty(seg), iv = [iv; min(seg(:,2),seg(:,4)) max(seg(:,2),seg(:,4))]; end
gap = 0; count = 0; if size(iv,1) < 2, return; end
iv = sortrows(iv); hi = iv(1,2);
for k = 2:size(iv,1)
    if iv(k,1) > hi
        g = iv(k,1)-hi; gap = max(gap,g); count = count + (g > threshold); hi = iv(k,2);
    else
        hi = max(hi,iv(k,2));
    end
end
end

% ======================================================================
% 按源到各目标的实际路径统计折线形状。
function [paths,trees,leaves] = leafPaths(lines,points,kids,tree,tol)
% One polyline per source-to-target path. A Simulink tree stores its trunk on
% the root handle and each branch on a child; concatenating root→leaf gives the
% full sequence of physical segments for one receiver.
paths = cell(0,1); trees = zeros(0,1); leaves = zeros(0,1);
n = numel(lines); if n == 0, return; end
index = dictionary(lines(:),(1:n).');
isRoot = reshape(tree == (1:n).',[],1);
for r = reshape(find(isRoot),1,[])
    si = {r}; sp = {cleanPoly(points{r},tol)};
    while ~isempty(si)
        idx = si{end}; poly = sp{end}; si(end) = []; sp(end) = [];
        ch = kids{idx};
        if isempty(ch)
            if size(poly,1) >= 2
                paths{end+1,1} = poly; trees(end+1,1) = tree(idx); leaves(end+1,1) = lines(idx); %#ok<AGROW>
            end
            continue
        end
        for c = reshape(ch,1,[])
            if ~isKey(index,c), continue; end
            ci = index(c);
            si{end+1} = ci; sp{end+1} = joinPoly(poly,cleanPoly(points{ci},tol),tol); %#ok<AGROW>
        end
    end
end
end

function P = cleanPoly(P,tol)
P = double(P);
if size(P,1) < 2, return; end
keep = true(size(P,1),1);
for i = 2:size(P,1)
    if all(abs(P(i,:)-P(i-1,:)) <= tol), keep(i) = false; end
end
P = P(keep,:);
end

function P = joinPoly(A,B,tol)
if isempty(A), P = B; return; end
if isempty(B), P = A; return; end
k = 1;
while k <= size(B,1) && all(abs(B(k,:)-A(end,:)) <= tol), k = k+1; end
P = [A; B(k:end,:)];
end

function [na,nb] = pathShapeDefects(paths,trees,tol)
% AntiClockwiseEdges: L,D,R or R,U,L over 3 consecutive segments.
% EdgeWithBulge: U,R,U,L or D,R,D,L over 4 consecutive segments.
na = 0; nb = 0;
if isempty(paths), return; end
treeA = false(max(trees),1); treeB = false(max(trees),1);
for k = 1:numel(paths)
    D = directions(paths{k},tol); n = numel(D);
    for i = 1:n-2
        if (D(i)==2 && D(i+1)==3 && D(i+2)==1) || (D(i)==1 && D(i+1)==4 && D(i+2)==2)
            treeA(trees(k)) = true;
        end
    end
    for i = 1:n-3
        if (D(i)==4 && D(i+1)==1 && D(i+2)==4 && D(i+3)==2) || ...
                (D(i)==3 && D(i+1)==1 && D(i+2)==3 && D(i+3)==2)
            treeB(trees(k)) = true;
        end
    end
end
na = nnz(treeA); nb = nnz(treeB);
end

function D = directions(P,tol)
% 1 right, 2 left, 3 down, 4 up. Diagonal segments have no direction.
D = zeros(0,1); if size(P,1) < 2, return; end
d = diff(P,1,1);
for i = 1:size(d,1)
    if abs(d(i,1)) > tol && abs(d(i,2)) > tol, continue; end
    if abs(d(i,1)) > tol
        if d(i,1) > 0, D(end+1,1) = 1; else, D(end+1,1) = 2; end %#ok<AGROW>
    elseif abs(d(i,2)) > tol
        if d(i,2) > 0, D(end+1,1) = 3; else, D(end+1,1) = 4; end %#ok<AGROW>
    end
end
end

function n = countTopPortClaws(paths,leaves,tol)
% ClawLikeRoutedEdgeToTopPort: the last four segments into a top port are
% horizontal, up, horizontal, vertical.
n = 0; counted = [];
for k = 1:numel(paths)
    P = paths{k};
    if size(P,1) < 5, continue; end
    D = directions(P,tol); if numel(D) < 4, continue; end
    last4 = D(end-3:end);
    if ~(ismember(last4(1),[1 2]) && last4(2)==4 && ismember(last4(3),[1 2]) && ismember(last4(4),[3 4]))
        continue
    end
    h = leaves(k); if h <= 0, continue; end
    dp = get_param(h,'DstPortHandle'); dp = dp(dp > 0);
    for q = reshape(dp,1,[])
        if ismember(q,counted), continue; end
        pb = get_param(q,'Parent');
        bp = get_param(pb,'Position'); pp = get_param(q,'Position');
        if pp(2) <= bp(2)+tol          % top edge port
            n = n + 1; counted(end+1) = q; %#ok<AGROW>
        end
    end
end
end

function [n,total] = countOffGridPorts(blocks,tol)
% EastWestPortsNotOnSimulinkGrid: east/west anchors must sit on the 5 grid.
% Simulink draws a port anchor 5 px outside the block rectangle, so edge
% membership uses a wider band than the value tolerance.
n = 0; total = 0; near = 10;
for b = 1:numel(blocks)
    try
        bp = double(get_param(blocks(b),'Position'));
        ph = get_param(blocks(b),'PortHandles');
    catch
        continue
    end
    hs = [ph.Inport(:); ph.Outport(:)]; hs = hs(hs > 0);
    for q = reshape(hs,1,[])
        try, pp = double(get_param(q,'Position')); catch, continue; end
        if abs(pp(1)-bp(1)) <= near || abs(pp(1)-bp(3)) <= near
            total = total + 1;
            if abs(pp(2)/5 - round(pp(2)/5))*5 > tol, n = n + 1; end
        end
    end
end
end

function n = countSplitBeyond80(lines,points,kids,tol)
% EdgesSplitTooFarFromAdjacentTargetPorts: two signals from the same branch
% into adjacent ports of one block must split within 80 px of that port.
n = 0; seen = strings(0,1);
nL = numel(lines);
for idx = 1:nL
    ch = kids{idx}; if numel(ch) < 2, continue; end
    P = points{idx}; if size(P,1) < 2, continue; end
    splitX = P(end,1);
    dests = struct('child',{},'block',{},'port',{},'x',{});
    for ci = 1:numel(ch)
        % all leaves below this child
        stack = ch(ci);
        while ~isempty(stack)
            h = stack(1); stack(1) = [];
            sub = get_param(h,'LineChildren'); sub = sub(sub > 0);
            if isempty(sub)
                dp = get_param(h,'DstPortHandle'); dp = dp(dp > 0);
                for q = reshape(dp,1,[])
                    pb = get_param(q,'Parent');
                    [~,pnum] = portIndex(pb,q);
                    pp = get_param(q,'Position');
                    dests(end+1) = struct('child',ci,'block',pb,'port',pnum,'x',pp(1)); %#ok<AGROW>
                end
            else
                stack = [stack; sub(:)]; %#ok<AGROW>
            end
        end
    end
    for a = 1:numel(dests)
        for b = a+1:numel(dests)
            if dests(a).child == dests(b).child, continue; end
            if ~strcmp(dests(a).block,dests(b).block), continue; end
            if abs(dests(a).port-dests(b).port) ~= 1, continue; end
            key = string(dests(a).block)+"#"+string(min(dests(a).port,dests(b).port));
            if ismember(key,seen), continue; end
            if abs(splitX-dests(a).x) > 80
                n = n + 1; seen(end+1,1) = key; %#ok<AGROW>
            end
        end
    end
end
end

function [i,pnum] = portIndex(block,h)
% Index of a port handle in its block's Inport or Outport list.
pnum = 0;
ph = get_param(block,'PortHandles');
for side = {'Inport','Outport'}
    list = ph.(side{1});
    k = find(list == h,1);
    if ~isempty(k), i = k; pnum = k; return; end
end
i = 0;
end

function total = tooSmallLineLineDistance(seg,tol,minDist)
% getTotalLengthOfTooSmallLineLineDistance: overlap length of different nets
% whose parallel segments are closer than the minimum line-line distance.
total = 0; if isempty(seg), return; end
d = seg(:,3:4)-seg(:,1:2);
hz = abs(d(:,2)) <= tol; vt = abs(d(:,1)) <= tol;
% horizontal pairs
h = find(hz);
if ~isempty(h)
    [~,o] = sort(seg(h,2)); h = h(o); y = seg(h,2);
    for ii = 1:numel(h)
        a = h(ii);
        for jj = ii+1:numel(h)
            b = h(jj); dy = abs(y(jj)-y(ii));
            if dy >= minDist, break; end
            if seg(a,5) == seg(b,5), continue; end
            ov = min(max(seg(a,1),seg(a,3)),max(seg(b,1),seg(b,3))) - ...
                 max(min(seg(a,1),seg(a,3)),min(seg(b,1),seg(b,3)));
            if ov > tol, total = total + ov; end
        end
    end
end
% vertical pairs
v = find(vt);
if ~isempty(v)
    [~,o] = sort(seg(v,1)); v = v(o); x = seg(v,1);
    for ii = 1:numel(v)
        a = v(ii);
        for jj = ii+1:numel(v)
            b = v(jj); dx = abs(x(jj)-x(ii));
            if dx >= minDist, break; end
            if seg(a,5) == seg(b,5), continue; end
            ov = min(max(seg(a,2),seg(a,4)),max(seg(b,2),seg(b,4))) - ...
                 max(min(seg(a,2),seg(a,4)),min(seg(b,2),seg(b,4)));
            if ov > tol, total = total + ov; end
        end
    end
end
end

function n = countStackingStacks(lines,points,kids,tree,blocks,tol)
% StackingEdgeSteps: more than 7 consecutive staircase pairs around one block.
% A pair counts when both edges are unsplit, do not share a source port or a
% source+target node, and overlap in both a vertical and a horizontal segment.
n = 0; nL = numel(lines); if nL == 0 || isempty(blocks), return; end
maxT = max(tree);
leafCount = zeros(maxT,1);
segOf = cell(maxT,1);
srcPortOf = zeros(maxT,1);
for idx = 1:nL
    if isempty(kids{idx}), leafCount(tree(idx)) = leafCount(tree(idx)) + 1; end
end
for t = 1:maxT
    r = t;
    if r > nL || tree(r) ~= t, r = find(tree == t,1); end
    if ~isempty(r), srcPortOf(t) = get_param(lines(r),'SrcPortHandle'); end
end
for idx = 1:nL
    t = tree(idx); P = double(points{idx}); if size(P,1) < 2, continue; end
    d = diff(P,1,1); keep = find(any(abs(d) > tol,2));
    if isempty(keep), continue; end
    segOf{t} = [segOf{t}; P(keep,:), P(keep+1,:)]; %#ok<AGROW>
end
bmap = dictionary(double(blocks(:)),(1:numel(blocks)).');
dstMap = cell(numel(blocks),1); srcMap = cell(numel(blocks),1);
for idx = 1:nL
    if ~isempty(kids{idx}), continue; end
    t = tree(idx); sp = srcPortOf(t); if sp <= 0, continue; end
    sblk = get_param(get_param(sp,'Parent'),'Handle');
    dp = get_param(lines(idx),'DstPortHandle'); dp = dp(dp > 0);
    for q = reshape(dp,1,[])
        pb = get_param(q,'Parent'); bh = get_param(pb,'Handle');
        if ~isKey(bmap,bh), continue; end
        b = bmap(bh); [~,pn] = portIndex(pb,q); pp = double(get_param(q,'Position'));
        dstMap{b} = [dstMap{b}; t, pp(2), pn, sp, sblk, bh]; %#ok<AGROW>
    end
end
leafMask = cellfun(@isempty,kids);
for t = 1:maxT
    sp = srcPortOf(t); if sp <= 0, continue; end
    pb = get_param(get_param(sp,'Parent'),'Handle');
    if ~isKey(bmap,pb), continue; end
    b = bmap(pb); pp = double(get_param(sp,'Position'));
    % unsplit trees are the only ones stackRun accepts; record their target
    tblk = 0; leaf = find(tree == t & leafMask, 1);
    if ~isempty(leaf)
        dp = get_param(lines(leaf),'DstPortHandle'); dp = dp(dp > 0);
        if ~isempty(dp), tblk = get_param(get_param(dp(1),'Parent'),'Handle'); end
    end
    srcMap{b} = [srcMap{b}; t, pp(2), 0, sp, pb, tblk]; %#ok<AGROW>
end
for b = 1:numel(blocks)
    n = n + stackRun(dstMap{b},segOf,leafCount,tol);
    n = n + stackRun(srcMap{b},segOf,leafCount,tol);
end
end

function inc = stackRun(rows,segOf,leafCount,tol)
% rows: [tree, y, portNumber, srcPortHandle, srcBlock, dstBlock]; one staircase
% run per block. Pairs sharing both source and target nodes are excluded.
inc = 0; if size(rows,1) < 2, return; end
rows = sortrows(rows,2);
run = 0;
for i = 1:size(rows,1)-1
    a = rows(i,1); b = rows(i+1,1);
    ok = a ~= b && leafCount(a) == 1 && leafCount(b) == 1 && rows(i,4) ~= rows(i+1,4) && ...
        ~(rows(i,5) == rows(i+1,5) && rows(i,6) == rows(i+1,6));
    if ok
        sa = segOf{a}; sb = segOf{b};
        ok = ~isempty(sa) && ~isempty(sb) && overlapsBoth(sa,sb,tol);
    end
    if ok, run = run + 1; else, run = 0; end
    if run > 7, inc = 1; return; end
end
end

function tf = overlapsBoth(A,B,tol)
va = abs(A(:,3)-A(:,1)) <= tol; vb = abs(B(:,3)-B(:,1)) <= tol;
ha = abs(A(:,4)-A(:,2)) <= tol; hb = abs(B(:,4)-B(:,2)) <= tol;
tf = overlapAny(A(va,:),B(vb,:),2) && overlapAny(A(ha,:),B(hb,:),1);
end

function tf = overlapAny(A,B,ax)
% Any a in A and b in B overlap strictly along axis ax (1=x, 2=y).
tf = false; if isempty(A) || isempty(B), return; end
if ax == 1
    lo = max(min(A(:,1),A(:,3)),min(B(:,1),B(:,3)).'); hi = min(max(A(:,1),A(:,3)),max(B(:,1),B(:,3)).');
else
    lo = max(min(A(:,2),A(:,4)),min(B(:,2),B(:,4)).'); hi = min(max(A(:,2),A(:,4)),max(B(:,2),B(:,4)).');
end
tf = any(hi(:) - lo(:) > 1e-9);
end

function n = countSelfCrossingLoops(roots,leaves,paths,blocks,tol)
% Count each directed block cycle once. An edge owns only the root-to-pin
% paths for that pair of blocks, not every sibling branch of their drivers.
n=0; nb=numel(blocks);
if isempty(paths) || nb==0, return; end
if nb>120, n=NaN; return; end
index=dictionary(blocks(:),(1:nb).');
legs=cell(nb,nb); next=cell(nb,1);
for k=1:numel(paths)
    sp=get_param(roots(k),'SrcPortHandle'); dp=get_param(leaves(k),'DstPortHandle');
    if ~isscalar(sp)||sp<=0||~isscalar(dp)||dp<=0, continue; end
    a=get_param(get_param(sp,'Parent'),'Handle'); b=get_param(get_param(dp,'Parent'),'Handle');
    if ~isKey(index,a)||~isKey(index,b), continue; end
    u=index(a); v=index(b); if u==v, continue; end
    if isempty(legs{u,v}), next{u}(end+1)=v; end
    p=paths{k}; legs{u,v}=[legs{u,v};p(1:end-1,:) p(2:end,:)];
end
% Starting at the smallest vertex removes rotations; parallel pins have
% already been merged. Never publish a partial count as an exact result.
cyclesLeft=50+150*(nb<=40); stepsLeft=20000+30000*(nb<=40);
for s=1:nb
    stack={s};
    while ~isempty(stack)
        if stepsLeft==0, n=NaN; return; end
        path=stack{end}; stack(end)=[]; stepsLeft=stepsLeft-1; u=path(end);
        for v=next{u}
            if v==s
                if cyclesLeft==0, n=NaN; return; end
                cyclesLeft=cyclesLeft-1;
                ix=sub2ind([nb nb],path,[path(2:end) s]);
                n=n+cycleCrosses(legs(ix),tol);
            elseif v>s && ~any(path==v)
                stack{end+1}=[path v]; %#ok<AGROW>
            end
        end
    end
end
end

function tf=cycleCrosses(edges,tol)
% Different legs are different signals; reuse the canvas' pixel tolerance.
rows=vertcat(edges{:}); owner=repelem((1:numel(edges)).',cellfun(@(p)size(p,1),edges(:)));
tf=countCrossings([rows owner],rows(:,3:4)-rows(:,1:2),tol)>0;
end

function n = numCoordinates(x,tol)
if tol == 0 || isempty(x)
    n = numel(unique(x));
else
    n = numel(uniquetol(x,tol,'DataScale',1));
end
end

function z = cross2(u,v)
z = u(:,1).*v(:,2) - u(:,2).*v(:,1);
end

function [n,pairs] = countCrossings(seg, d, tol)
% x 扫描，只对包围盒相交的异树候选做参数交点计算；不构造段数平方矩阵。
n = 0;
if nargout>1, pairs=zeros(0,2); end
lo = min(seg(:,1:2),seg(:,3:4)); hi = max(seg(:,1:2),seg(:,3:4));
[~,order] = sort(lo(:,1));
margin = tol ./ hypot(d(:,1),d(:,2));  % 距端点 tol 像素以内不算内部交叉
active = zeros(0,1);
for k = 1:numel(order)
    i = order(k);
    active = reshape(active(hi(active,1) >= lo(i,1)),[],1);
    j = reshape(active(seg(active,5) ~= seg(i,5) & hi(active,2) >= lo(i,2) & lo(active,2) <= hi(i,2)),[],1);
    den = cross2(d(i,:),d(j,:));
    use = den ~= 0;
    j = j(use); den = den(use);
    q = seg(j,1:2)-seg(i,1:2);
    t = cross2(q,d(j,:))./den; u = cross2(q,d(i,:))./den;
    hit = t > margin(i) & t < 1-margin(i) & u > margin(j) & u < 1-margin(j);
    count=nnz(hit);
    if nargout>1 && count>0
        pairs(n+(1:count),:)=[repmat(i,count,1) j(hit)];
    end
    n = n + count;
    active = [active(:); i];
end
end

function [overlaps, area] = blockFootprint(pos,tol)
% 在相邻 x 边界间，已占面积是活动矩形的 y 区间并集，不能重复加重叠面积。
overlaps = 0; area = 0;
pos = pos(pos(:,3)>pos(:,1) & pos(:,4)>pos(:,2),:);
n = size(pos,1);
[x,event] = sort([pos(:,1); pos(:,3)]);
active = zeros(0,1);
for k = 1:numel(x)
    if k > 1 && x(k) > x(k-1) && ~isempty(active)
        [top,ord] = sort(pos(active,2));
        bottom = pos(active(ord),4);
        prevBottom = [-Inf; cummax(bottom(1:end-1))];
        height = sum(max(0,bottom-max(top,prevBottom)));
        area = area + (x(k)-x(k-1))*height;
    end
    i = event(k);
    if i <= n
        dx = min(pos(active,3),pos(i,3)) - x(k);
        dy = min(pos(active,4),pos(i,4)) - max(pos(active,2),pos(i,2));
        overlaps = overlaps + nnz(dx > tol & dy > tol);
        active = [active(:); i];
    else
        active(active == i-n) = [];
    end
end
end

function n = countBlockHits(seg, d, pos, tol)
% 开矩形裁剪：斜线也能穿块，贴边、仅碰角、仅在端口边界相接不算。
lo = min(seg(:,1:2),seg(:,3:4)); hi = max(seg(:,1:2),seg(:,3:4));
hit = false(size(seg,1),1);
for b = 1:size(pos,1)
    lower = pos(b,1:2)+tol; upper = pos(b,3:4)-tol;
    if any(lower >= upper), continue; end
    j = find(~hit & all(hi > lower & lo < upper,2));
    axisAligned = any(d(j,:) == 0,2);
    hit(j(axisAligned)) = true;
    j = j(~axisAligned);
    if ~isempty(j)
        t1 = (lower-seg(j,1:2))./d(j,:);
        t2 = (upper-seg(j,1:2))./d(j,:);
        enter = max(0,max(min(t1,t2),[],2));
        leave = min(1,min(max(t1,t2),[],2));
        hit(j) = enter < leave;
    end
end
n = nnz(hit);
end

function C = checkPortBlocks(blocks, pos, tol)
C = struct('numPortBlocks',0,'numIncorrectX',0,'numIncorrectYOrder',0, ...
    'numInputYInversions',0,'numOutputYInversions',0);
types = paramCells(blocks,'BlockType');
for side = {'Inport','Outport'}
    idx = find(strcmp(types,side{1}));
    ports = str2double(paramCells(blocks(idx),'Port'));
    valid = isfinite(ports);
    [ports,ord] = sort(ports(valid));
    idx = idx(valid); idx = idx(ord);
    C.numPortBlocks = C.numPortBlocks + numel(idx);
    if numel(idx) < 2, continue; end
    % Legacy field names refer to alignment and order. For uniformly
    % vertical ports the common edge is horizontal; compare columns instead.
    orientation=paramCells(blocks(idx),'Orientation');
    if all(strcmp(orientation,'down')) || all(strcmp(orientation,'up'))
        C.numIncorrectX=C.numIncorrectX+numCoordinates(pos(idx,2),tol)-1;
        y=pos(idx,1);
    else
        C.numIncorrectX=C.numIncorrectX+numCoordinates(pos(idx,1),tol)-1;
        y=pos(idx,2);
    end
    % 按端口号检查所有逆序/同位对；同号不强加次序。
    invCount=0;
    for k = 2:numel(idx)
        invCount=invCount+nnz(ports(1:k-1) < ports(k) & y(1:k-1) >= y(k)-tol);
    end
    C.numIncorrectYOrder=C.numIncorrectYOrder+invCount;
    if strcmp(side{1},'Inport'), C.numInputYInversions=invCount; else, C.numOutputYInversions=invCount; end
end
end

function s = weightedScore(S)
% 原展示分的归一化及权重不变。空图和无边图也由同一组有限测量值计算。
n = max(S.numSignalLines,1); fill = max(S.numBlocks,1);
s = 10*S.numCrossings/n + 3*S.numBends/n + 10*S.numNonOrthogonalSegments/n ...
    + 5*S.numLinesNotLeftToRight/n + 2*S.numLinesCrossingBlocks/n ...
    + 20*S.numBlockOverlaps/fill + 2*S.portBlockChecks.numIncorrectX ...
    + 8*S.portBlockChecks.numIncorrectYOrder + S.unusedSpaceRatio ...
    + 0.05*S.totalLineLength/(100*fill) + 0.5*(S.uniqueLRBoundaries/fill);
end
