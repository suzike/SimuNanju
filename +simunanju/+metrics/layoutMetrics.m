function S = layoutMetrics(sys, opts)
%LAYOUTMETRICS 只读测量当前图层；sys 可以是模型/子系统的路径或句柄。
%   S = simunanju.metrics.layoutMetrics(sys, 'Tolerance', 0.5)
%   IncludeBranches（默认 true）按线树计入每条分支；false 只测根线段。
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

[lines, tree, degree] = lineForest(sysH, opts.IncludeBranches);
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
S.numCrossings = countCrossings(seg, d, tol);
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
    'name',   {'numLabelsNotBelowNextToSource', 'totalTooSmallLineLineDistance'}, ...
    'reason', {'本版没有测量标签相对源端的渲染位置', ...
               '本版没有统计平行走线间距不足的长度'});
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

function [lines, tree, degree] = lineForest(sys, includeBranches)
% Lines 给出本图层各棵树的根。LineChildren 是直接子线的句柄（不是
% DstPortHandle，也不假设子线句柄在 find_system 的结果中连续或齐全）。
roots = get_param(sys,'Lines');
lines = zeros(0,1);
if ~isempty(roots), lines = reshape([roots.Handle],[],1); end
tree = (1:numel(lines)).';
degree = zeros(size(lines));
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
    next = vertcat(children{:});  % 不等出度，按列拼接；共享干线只访问一次
    if ~isempty(next)
        dest = last+(1:numel(next));
        lines(dest,1) = next;
        tree(dest,1) = reshape(repelem(tree(layer),counts),[],1);
    end
    first = last+1;
end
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

function n = countCrossings(seg, d, tol)
% x 扫描，只对包围盒相交的异树候选做参数交点计算；不构造段数平方矩阵。
n = 0;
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
    n = n + nnz(t > margin(i) & t < 1-margin(i) & u > margin(j) & u < 1-margin(j));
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
C = struct('numPortBlocks',0,'numIncorrectX',0,'numIncorrectYOrder',0);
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
    for k = 2:numel(idx)
        C.numIncorrectYOrder = C.numIncorrectYOrder + ...
            nnz(ports(1:k-1) < ports(k) & y(1:k-1) >= y(k)-tol);
    end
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
