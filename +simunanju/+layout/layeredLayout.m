function [xy, info] = layeredLayout(n, sz, edges, opts)
%LAYEREDLAYOUT  Sugiyama 分层布局（纯计算，不碰模型）。
%
%   [xy, info] = simunanju.layout.layeredLayout(n, sz, edges, Name, Value, ...)
%
%   n     块数
%   sz    n×2 [宽 高]
%   edges m×4 [源块 目标块 源出端口号 目标入端口号]（端口号 1 基；
%             只有前两列时按单端口处理）
%
%   InOffset/OutOffset：每块一个 cell，元素 j 为端口 j 相对块顶的像素偏移。
%   省略、空元素或 NaN 表示按 高度*j/(端口数+1) 估算。端口数可用 NIn/NOut
%   指定；省略时由偏移表长度或已连接的最大端口号推断。
%   RootNodes：优先作为 DFS 入口的核心块索引（1 基，例如 G.rootNodes）。
%   无提示时优先自然源、首输入或其他输入没有内部驱动的块；再按索引破平局。
%   回边不参与分层；对齐始终使用信号的实际源/目标。xy 为各块左上角。
%
%   跨越多层的边会插入 dummy 节点参与排序与坐标分配，因此长边不再对
%   交叉最小化不可见。层内排序用坐标感知重心 + 最优保留 + 相邻交换。
%   info.crossings 只统计已展开的相邻层前向边序交叉。info.routes 按输入边原序
%   返回；自环、回边和超出 MaxDummies 总预算时的长边留空，交给图形路由器。

arguments
    n (1,1) double {mustBeReal,mustBeFinite,mustBeInteger,mustBeNonnegative}
    sz (:,:) double {mustBeReal,mustBeFinite,mustBeNonnegative}
    edges (:,:) double {mustBeReal,mustBeFinite,mustBeInteger,mustBePositive}
    opts.HGap (1,1) double {mustBeReal,mustBeFinite,mustBeNonnegative} = 70
    opts.VGap (1,1) double {mustBeReal,mustBeFinite,mustBeNonnegative} = 40
    opts.OrderIterations (1,1) double {mustBeInteger,mustBeNonnegative} = 8
    opts.SmoothPasses (1,1) double {mustBeInteger,mustBeNonnegative} = 4
    opts.NIn double {mustBeInteger,mustBeNonnegative} = []
    opts.NOut double {mustBeInteger,mustBeNonnegative} = []
    opts.InOffset cell = {}
    opts.OutOffset cell = {}
    opts.InPoint cell = {}
    opts.OutPoint cell = {}
    opts.InSide cell = {}
    opts.OutSide cell = {}
    opts.RootNodes double {mustBeInteger,mustBePositive} = []
    opts.DummyGap (1,1) double {mustBeReal,mustBeFinite} = -1   % <0 = auto
    opts.NodeGap (1,1) double {mustBeReal,mustBeFinite} = -1    % <0 = structural default
    opts.FanoutBalance (1,1) logical = false
    opts.MaxDummies (1,1) double {mustBeInteger,mustBeNonnegative} = 2048
    opts.Transpose (1,1) logical = true
    opts.BalanceLayers (1,1) logical = false
    opts.PortRows (1,1) logical = true
    opts.PlacementOnly (1,1) logical = false % logical links must never become channel routes
    % Off by default: measured as an exact no-op on all 11 benchmark models
    % (the greedy row choice is already 1-opt), so paying a pairwise crossing
    % count per candidate buys nothing yet. Kept for a future JOINT optimiser
    % that can move several edges at once; feasibleRows.m is its verified base.
    opts.RowSearch (1,1) logical = false
    % Opt-in: exact one-layer permutation for small ranks, reinsertion for wider ones.
    opts.Sift (1,1) logical = false
    opts.SiftPins (1,1) logical = false    % break endpoint ties by actual pin row
    opts.InputAnchors (:,2) double {mustBeInteger,mustBePositive} = zeros(0,2)  % [core node, external port number]
    opts.OutputAnchors (:,2) double {mustBeInteger,mustBePositive} = zeros(0,2)
    opts.InitialY (:,1) double = []
    opts.PreserveOrder (1,1) logical = false
    opts.Stagger (1,1) logical = true
    opts.RowOrderSearch (1,1) logical = true
    opts.LastNodes double = []
    opts.DelayBranches (1,1) logical = false
    opts.JointOrder (1,1) logical = false
    opts.FoldFeedback (1,1) logical = false
    opts.IsolatedPack (1,1) string {mustBeMember(opts.IsolatedPack,["perimeter","area"])} = "perimeter"
end

if n == 0 && isequal(size(sz), [0 0]), sz = zeros(0,2); end
if ~isequal(size(sz), [n 2])
    error('simunanju:layout:Size', 'sz must be n-by-2 [width height].');
end
if ~isempty(opts.InitialY) && numel(opts.InitialY) ~= n
    error('simunanju:layout:InitialY', 'InitialY must have one entry per node.');
end
if isequal(size(edges), [0 0]), edges = zeros(0,4); end
if size(edges,2) == 2
    edges = [edges, ones(size(edges,1),2)];
elseif size(edges,2) ~= 4
    error('simunanju:layout:Edges', 'edges must have 2 or 4 columns.');
end
roots = opts.RootNodes;
lastNodesInput = opts.LastNodes(:);
if (~isempty(roots) && ~isvector(roots)) || any(roots(:) > n) || any(edges(:,1:2) > n, 'all') || ...
        any(opts.InputAnchors(:,1)>n) || any(opts.OutputAnchors(:,1)>n) || ...
        any(~isfinite(lastNodesInput) | lastNodesInput < 1 | lastNodesInput > n | ...
        lastNodesInput ~= fix(lastNodesInput))
    error('simunanju:layout:NodeIndex', 'Edge endpoints, roots and anchored nodes must index 1:n.');
end

% 保留物理方向与两端端口；自环不约束层次，但端口编号仍须合法。
[e,~,inputRow] = unique(edges, 'rows');
outY = edgeOffsets(sz(:,2), e(:,1), e(:,3), opts.NOut, opts.OutOffset, 'Out');
[inY, nin] = edgeOffsets(sz(:,2), e(:,2), e(:,4), opts.NIn, opts.InOffset, 'In');
keep = e(:,1) ~= e(:,2);
src = e(keep,1); dst = e(keep,2); outPort = e(keep,3); inPort = e(keep,4);
outY = outY(keep); inY = inY(keep);
m = numel(src);
xy = zeros(n,2);
info = struct('layers', 0, 'reversedEdges', 0, 'crossings', 0, 'dummies', 0, ...
    'requestedDummies',0, 'deferredLongEdges',0, 'balancedLayers', 0, ...
    'polishedRows', 0, 'alignedRows', 0);
info.routes = cell(size(edges,1),1);
if n == 0, return; end

edgeIds = (1:m)';
outE = groupRows(src, edgeIds, n);
inE  = groupRows(dst, edgeIds, n);

% ---------------- 1. 去环：优先由主输入进入闭环 ----------------
hasInput = false(n,1); hasInput(dst) = true;
hasFirst = false(n,1); hasFirst(dst(inPort == 1)) = true;
missingInput = nin > cellfun(@numel, inE);
starts = [roots(:); find(~hasInput); find(hasInput & ~hasFirst); find(missingInput); (1:n)'];
[back,finish] = feedbackEdgeSet(src,dst,n,starts);
info.reversedEdges = nnz(back);

% ---------------- 2. 沿非回边分层（Kahn 拓扑序） ----------------
folded = false(m,1);
foldPairs = zeros(0,2);
if opts.FoldFeedback && any(back) && n <= 24
    compF = sccLabels(src,dst,n);
    for c = 1:max(compF)
        members = find(compF == c);
        if numel(members) < 2 || numel(members) > 8, continue; end
        inComp = compF(src) == c & compF(dst) == c;
        backSource = unique(src(inComp & back));
        if numel(backSource) ~= 1, continue; end
        buffer = backSource;
        if numel(members) == 2
            % A two-block plant/controller loop has one forward edge between
            % the same pair. Folding keeps both facing sides adjacent in one
            % column, which is shorter than a long outer return loop.
            incoming = find(dst == buffer & ~back & compF(src) == c);
            if numel(incoming) ~= 1, continue; end
            folded(incoming) = true;
            foldPairs(end+1,:) = [buffer src(incoming)]; %#ok<AGROW>
            continue
        end
        % Fold only a single-in/single-out state buffer. This keeps the
        % constraint change local: its entry becomes an intra-column edge and
        % its sole return edge is already cut as feedback.
        if nnz(dst == buffer) ~= 1 || nnz(src == buffer) ~= 1, continue; end
        incoming = find(dst == buffer & ~back);
        if numel(incoming) ~= 1, continue; end
        pred = src(incoming);
        if compF(pred) ~= c, continue; end
        folded(incoming) = true;
        foldPairs(end+1,:) = [buffer pred]; %#ok<AGROW>
    end
end
fwdOut = outE; fwdIn = inE;
activeLayering = ~back & ~folded;
if any(~activeLayering)
    fwdOut = groupRows(src(activeLayering), edgeIds(activeLayering), n);
    fwdIn  = groupRows(dst(activeLayering), edgeIds(activeLayering), n);
end
layer = ones(n,1);
for t = n:-1:1
    v = finish(t);
    nb = dst(fwdOut{v});
    if ~isempty(nb), layer(nb) = max(layer(nb), layer(v) + 1); end
end
for q = 1:size(foldPairs,1)
    layer(foldPairs(q,1)) = layer(foldPairs(q,2));
end
if ~isempty(foldPairs)
    info.foldedFeedbackStates = size(foldPairs,1);
end
L = max(layer);
% ---------------- 2b. 层平衡：减少长边 ----------------
% ASAP gives every node its earliest layer, so long edges are common. A node
% may move later within its slack without breaking any constraint: moving it
% later costs one dummy per incoming edge and saves one per outgoing edge, so
% shift nodes whose out-degree exceeds their in-degree and vice versa. Fewer
% dummies means fewer long horizontal runs, hence fewer crossings and bends.
if opts.BalanceLayers && n > 1
    degOut = accumarray(src(~back), 1, [n 1]);
    degIn = accumarray(dst(~back), 1, [n 1]);
    moved = 0;
    % A successor can choose to stay at its earliest rank. Only use slack
    % actually released by the already placed successors, not hypothetical slack.
    for v = finish.'
        if degOut(v) > degIn(v)
            limit = min(layer(dst(fwdOut{v}))) - 1;
            if limit > layer(v), layer(v) = limit; moved = moved + 1; end
        end
    end
    L = max(layer);
    info.balancedLayers = moved;
end
if opts.DelayBranches && n > 1
    degOutB = accumarray(src(~back), 1, [n 1]);
    degInB = accumarray(dst(~back), 1, [n 1]);
    seeds = find(degInB > 0 & degOutB >= 2);
    shifted = false(n,1);
    shifted(seeds) = true;
    stack = seeds;
    while ~isempty(stack)
        u = stack(end); stack(end) = [];
        ids = find(src == u & ~back);
        for v = reshape(dst(ids),1,[])
            if ~shifted(v)
                shifted(v) = true;
                stack(end+1,1) = v; %#ok<AGROW>
            end
        end
    end
    if any(shifted)
        layer(shifted) = layer(shifted) + 1;
        L = max(layer);
        info.delayedBranches = nnz(shifted);
    end
end
if opts.NodeGap > 0
    nodeGap = opts.NodeGap;
elseif opts.BalanceLayers || opts.DelayBranches
    % Balanced layouts need room for distinct return corridors and
    % Simulink's 5 px port grid. 13 = 6 px logical node spacing + 5 px grid
    % quantisation + 2 px stroke clearance. One structural spacing applies to
    % every cyclic model; no model-specific tuning is performed.
    nodeGap = 13;
elseif any(back)
    if n <= 18
        nodeGap = 8;
    else
        nodeGap = 10;
    end
else
    nodeGap = opts.VGap;
end
[layer,info.splitFeeders] = simunanju.layout.splitIncompatibleFeeders( ...
    layer,src,dst,back,outY,inY,sz,nodeGap);
L = max(layer);
lastNodes = unique(lastNodesInput,'stable');
if ~isempty(lastNodes) && numel(lastNodes) < n
    outdeg = accumarray(src(~back),1,[n 1]);
    lastNodes = lastNodes(outdeg(lastNodes) == 0);
end
if ~isempty(lastNodes) && numel(lastNodes) < n
    nonTail = setdiff((1:n)',lastNodes,'stable');
    if ~isempty(nonTail)
        tailLayer = max(layer(nonTail)) + 1;
        candidate = layer; candidate(lastNodes) = tailLayer;
        newExtra = sum(max(0,candidate(dst(~back)) - candidate(src(~back)) - 1));
        if newExtra <= opts.MaxDummies
            layer = candidate; L = max(layer);
        end
    end
end
info.layers = L;

% ---------------- 3. 展开长边：插入 dummy 节点 ----------------
% 每条跨 span>1 的前向边变成 span 段相邻边。dummy 参与排序与坐标分配，
% 使长边不再绕过中间层；回边保持原样（只用于对齐，不参与分层排序）。
% Price expansion BEFORE allocating chains. The original DAG still fixes all
% ranks. Under pressure retain the most edges per dummy, never half a chain.
deferred = back | folded;
extra = max(0,layer(dst)-layer(src)-1);
extra(back | folded) = 0;
info.requestedDummies = sum(extra);
if info.requestedDummies > opts.MaxDummies
    [cost,idx] = sort(extra);
    skip = idx(cumsum(cost) > opts.MaxDummies);
    deferred(skip) = true;
    info.deferredLongEdges = numel(skip);
end
fwdIdx = find(~deferred);
fsrc = src(fwdIdx); fdst = dst(fwdIdx);
fOutY = outY(fwdIdx); fInY = inY(fwdIdx);
span = layer(fdst) - layer(fsrc);
nDummy = sum(extra(fwdIdx));
N = n + nDummy;
info.dummies = nDummy;

% 展开图的节点尺寸：dummy 用极小高度，避免把真实块撑开。
dummyH = 2;
szN = [sz; repmat([1 dummyH], nDummy, 1)];
isDummy = [false(n,1); true(nDummy,1)];
layerN = [layer; zeros(nDummy,1)];
% 每条展开边记录其“线 y”相对两端节点顶的偏移。
% 预分配：展开后边数 = sum(max(span,1))，避免逐条增长在大图上退化为 O(m^2)。
totalSeg = sum(max(span,1));
esrc = zeros(totalSeg,1); edst = zeros(totalSeg,1);
eSrcOff = zeros(totalSeg,1); eDstOff = zeros(totalSeg,1);
dummyAnchor = zeros(nDummy,1);
next = n; w = 0;
chains = cell(numel(fsrc),1);   % 每条前向边的展开节点链，供通道路由使用
for k = 1:numel(fsrc)
    a = fsrc(k); b = fdst(k); s = span(k);
    if s <= 1
        w = w + 1;
        esrc(w) = a; edst(w) = b;
        eSrcOff(w) = fOutY(k); eDstOff(w) = fInY(k);
        chains{k} = [a; b];
        continue
    end
    % 线在整条链上保持同一绝对 y：src 端口 -> dummy 中心 -> ... -> dst 端口
    chain = zeros(s-1,1);
    for j = 1:s-1
        next = next + 1; chain(j) = next;
        layerN(next) = layer(a) + j;
        if ~isempty(opts.InitialY)
            ya = opts.InitialY(a) + fOutY(k);
            yb = opts.InitialY(b) + fInY(k);
            dummyAnchor(next-n) = ya + (yb-ya)*j/s;
        end
    end
    nodes = [a; chain; b];
    chains{k} = nodes;
    offs = [fOutY(k); repmat(dummyH/2, s-1, 1); fInY(k)];
    for j = 1:numel(nodes)-1
        w = w + 1;
        esrc(w) = nodes(j); edst(w) = nodes(j+1);
        eSrcOff(w) = offs(j); eDstOff(w) = offs(j+1);
    end
end
M = numel(esrc);
if M == 0
    % 无边：仍按层堆叠给出确定坐标。
    order = groupRows(layer, (1:n)', L);
    if ~isempty(opts.InitialY)
        for l = 1:L
            nodes = order{l};
            [~,ix] = sortrows([opts.InitialY(nodes),nodes]);
            order{l} = nodes(ix);
        end
    end
    if opts.SiftPins
        pins=struct('srcY',[],'dstY',[],'inputs',opts.InputAnchors,'outputs',opts.OutputAnchors);
        [order,info.orderSearch]=simunanju.layout.siftOrder(order,esrc,edst,layerN,L,4,40,pins);
    end
    y = zeros(n,1);
    for l = 1:L
        nodes = order{l};
        y(nodes) = cumsum([0; sz(nodes(1:end-1),2) + opts.VGap]);
    end
    maxW = accumarray(layer, sz(:,1), [L 1], @max);
    layerX = cumsum([0; maxW(1:end-1,1) + opts.HGap]);
    xy = [layerX(layer), y - min(y)];
    return
end

NoutE = groupRows(esrc, (1:M)', N);
NinE  = groupRows(edst, (1:M)', N);
orderN = groupRows(layerN, (1:N)', L);

% ---------------- 4. 层内排序：坐标感知重心 + 最优保留 + 相邻交换 ----------------
% 初始序：真实块按原有索引，dummy 按其源节点位置插入，保证确定性。
posN = zeros(N,1);
if ~isempty(opts.InitialY)
    anchorN = [opts.InitialY(:); dummyAnchor];
else
    anchorN = zeros(N,1);
end
for l = 1:L
    nodes = orderN{l};
    if ~isempty(opts.InitialY)
        [~, ix] = sortrows([anchorN(nodes), nodes]);
    else
        [~, ix] = sortrows([isDummy(nodes), nodes]);
    end
    orderN{l} = nodes(ix);
    posN(orderN{l}) = 1:numel(nodes);
end
% 重心用“上一轮的实际 y 估计”而非纯序号：块高不同，序号重心会偏。
% 初始 y 用层内堆叠，之后每轮用上一轮坐标刷新。
deltaN = eSrcOff - eDstOff;   % y(dst) = y(src) + deltaN
fanGroups = cell(N,1);
for v = 1:N
    b = NoutE{v};
    if numel(b) < 2, continue; end
    [~,~,ug] = unique(round(eSrcOff(b)*1000));
    groups = cell(max(ug),1);
    for g = 1:max(ug), groups{g} = b(ug == g); end
    fanGroups{v} = groups(cellfun(@numel,groups) >= 2);
    if isempty(fanGroups{v}), fanGroups{v} = {}; end
end
if ~opts.PreserveOrder
    yEst = zeros(N,1);
    for l = 1:L
        nodes = orderN{l};
        yEst(nodes) = cumsum([0; szN(nodes(1:end-1),2) + opts.VGap]);
    end
    bestOrder = orderN; bestCross = inf;
    for it = 1:max(opts.OrderIterations,1)
        if mod(it,2) == 1
            sweep = 2:L; incident = NinE; peer = esrc; sgn = 1;
        else
            sweep = L-1:-1:1; incident = NoutE; peer = edst; sgn = -1;
        end
        for l = sweep
            nodes = orderN{l};
            if numel(nodes) < 2, continue; end
            bc = zeros(numel(nodes),1);
            for i = 1:numel(nodes)
                v = nodes(i); k = incident{v};
                if isempty(k)
                    bc(i) = yEst(v) + szN(v,2)/2;
                else
                    % 邻居中心 +/- 端口偏移差，得到本节点期望中心
                    bc(i) = median(yEst(peer(k)) + sgn*deltaN(k) + szN(v,2)/2);
                end
            end
            [~, ix] = sort(bc);   % 稳定排序：相同重心保留上一轮顺序
            orderN{l} = nodes(ix);
            posN(orderN{l}) = 1:numel(nodes);
            % 刷新本层 y 估计，供下一层重心使用
            yEst(orderN{l}) = cumsum([0; szN(orderN{l}(1:end-1),2) + opts.VGap]);
        end
        if opts.Transpose
            orderN = transposePass(orderN, NoutE, NinE, esrc, edst, posN, ...
                layerN, L, eSrcOff, eDstOff);
            for l = 1:L, posN(orderN{l}) = 1:numel(orderN{l}); end
        end
        c = countCrossingsExpanded(esrc, edst, posN, layerN, eSrcOff, eDstOff);
        if c < bestCross
            bestCross = c; bestOrder = orderN;
        end
        if c == 0, break; end
    end
    orderN = bestOrder;
    for l = 1:L, posN(orderN{l}) = 1:numel(orderN{l}); end
    if opts.Sift || opts.SiftPins
        pins=[];
        if opts.SiftPins
            pins=struct('srcY',eSrcOff,'dstY',eDstOff,'inputs',opts.InputAnchors,'outputs',opts.OutputAnchors);
        end
        [orderN,info.orderSearch]=simunanju.layout.siftOrder(orderN,esrc,edst,layerN,L,4,40,pins);
        for l = 1:L, posN(orderN{l}) = 1:numel(orderN{l}); end
    end
end

% ---------------- 5. x 坐标：层宽 + 通道 ----------------
maxW = accumarray(layerN, szN(:,1), [L 1], @max);
gapC = repmat(opts.HGap,max(L-1,0),1);
if L > 1 && ~isempty(fsrc)
    [~,~,fg] = unique([fsrc, round(fOutY*1000)],'rows');
    for c = 1:L-1
        spanC = layer(fsrc) <= c & layer(fdst) > c;
        laneCount = numel(unique(fg(spanC)));
        gapC(c) = max(gapC(c), 6*laneCount + 8);
    end
end
layerX = zeros(L,1);
for l = 2:L
    layerX(l) = layerX(l-1) + maxW(l-1) + gapC(l-1);
end

% ---------------- 6. y 坐标：端口对齐的保序回归 ----------------
% dummy 之间用较小间距，避免多条长边被无谓撑开。
dg = opts.DummyGap;
if dg < 0, dg = max(6, opts.VGap/4); end
dg = min(dg,nodeGap);
gapN = rowGaps(orderN,isDummy,nodeGap,dg);
% Adjacent terminal sinks have no downstream wire fanout and can share a
% tighter row pitch (matching MoRe's 6 px node pitch more closely).
outDegree = accumarray(src,1,[n 1]);
sinkReal = outDegree == 0;
for l = 1:L
    nodes = orderN{l};
    for q = 1:numel(nodes)-1
        a = nodes(q); b = nodes(q+1);
        if a <= n && b <= n && sinkReal(a) && sinkReal(b)
            gapN(a) = min(gapN(a),max(12,round(nodeGap*0.8)));
        end
    end
end
y = solveRows(orderN,szN,gapN,NinE,NoutE,deltaN,esrc,edst,L,M,fanGroups,opts.SmoothPasses);
gridOffsets = nan(N,1);
for gi = 1:n
    sideSets = {opts.InSide, opts.OutSide};
    offSets = {opts.InOffset, opts.OutOffset};
    ref = NaN;
    for ss = 1:2
        sides = sideSets{ss}; offs = offSets{ss};
        if gi <= numel(sides) && gi <= numel(offs) && ...
                numel(sides{gi}) == numel(offs{gi})
            kk = find(ismember(sides{gi}(:),[1 2]) & isfinite(offs{gi}(:)),1);
            if ~isempty(kk), ref = offs{gi}(kk); break; end
        end
    end
    if isfinite(ref), gridOffsets(gi) = ref; end
end
% Small graphs can have two layer swaps that are individually neutral but
% jointly remove a port-order crossing (for example a shared multi-input
% collector and its long-edge dummy). Search the layer-order combinations
% before the exact row solver so MILP aligns ports for the cross-free order.
if opts.JointOrder && ~opts.PreserveOrder && n <= 12 && N <= 24 && M > 0
    orderBefore = orderN;
    [orderN,jointStats] = smallJointOrder(orderN,szN,isDummy,nodeGap,dg, ...
        NinE,NoutE,deltaN,esrc,edst,eSrcOff,eDstOff,fanGroups,layerN,L,M, ...
        fwdIdx,fsrc,fdst,outPort(fwdIdx),fOutY,fInY,n,opts.SmoothPasses);
    if ~isequaln(orderN,orderBefore)
        gapN = rowGaps(orderN,isDummy,nodeGap,dg);
        y = solveRows(orderN,szN,gapN,NinE,NoutE,deltaN,esrc,edst,L,M, ...
            fanGroups,opts.SmoothPasses);
        for l = 1:L, posN(orderN{l}) = 1:numel(orderN{l}); end
    end
    info.smallJointOrder = jointStats;
end
[y,info.globalRows] = simunanju.layout.globalRowSolve(y,orderN,szN,gapN, ...
    esrc,edst,eSrcOff,eDstOff,chains,opts.FanoutBalance,gridOffsets);
info.gridOffsets = gridOffsets;
exactRows = isfield(info,'globalRows') && info.globalRows.applied;
% Pairwise row-order search is quadratic in expanded width and reruns PAVA
% for every adjacent swap. Keep it inside the exact-solver budget; wider
% graphs retain barycenter/transpose plus the bounded row solver.
if opts.RowOrderSearch && ~opts.PreserveOrder && N > 24 && N <= 80 && M > 0 && ~exactRows
    [orderN,y,gapN,rowStats] = optimizeRowOrder(orderN,y,gapN,szN,isDummy, ...
        nodeGap,dg,NinE,NoutE,deltaN,esrc,edst,eSrcOff,eDstOff, ...
        fanGroups,layerN,L,M,fwdIdx, ...
        fsrc,fdst,outPort(fwdIdx),fOutY,fInY,n,opts.SmoothPasses);
    for l = 1:L, posN(orderN{l}) = 1:numel(orderN{l}); end
    info.rowOrderSearch = rowStats;
end
% ---- 6b. 端口行微调 ----
% PAVA minimises deviation but does not guarantee that connected ports end up
% on the same row. A leftover few pixels forces two extra bends on that wire
% AND makes it cut through the verticals of other nets in the gap. Inside a
% layer the order and the minimum gaps are explicit here, so one small shift
% can be accepted or rejected exactly.
polished = 0;
if opts.PortRows && ~exactRows
    [y,polished] = polishRows(y, orderN, szN, gapN, deltaN, NinE, NoutE, ...
        esrc, edst, n);
    [y,aligned] = simunanju.layout.alignRowComponents(y,orderN,szN,gapN,layer, ...
        fsrc,fdst,chains,fOutY,fInY,n);
    info.alignedRows = aligned;
end
info.polishedRows = polished;

yShift = min(y(1:n));
yReal = y(1:n) - yShift;
edgeGap = max(8,min(70,round(opts.HGap*0.57)));
blockGap = max(12,min(30,round(edgeGap*0.6)));
% Staggered channel routing is quadratic in the number of expanded ranks.
% Keep it for normal diagrams and fall back to the bounded layer router for
% very deep dummy expansions.
staggered = opts.Stagger && N <= 200;
if staggered
    xNode = simunanju.layout.compactColumns(n,sz,fsrc,fdst,layer,yReal, ...
        'EdgeGap',edgeGap,'BlockGap',blockGap);
    isolated=true(n,1);
    if ~isempty(src), isolated([src;dst])=false; end
    [xNode,yReal]=simunanju.layout.packIsolatedBlocks(xNode,yReal,sz,isolated,blockGap,opts.IsolatedPack);
    xNode = relieveTerminalBlockers(xNode,yReal,sz,src,dst,fsrc,fdst, ...
        outPort(fwdIdx),inPort(fwdIdx),fOutY,fInY,opts.OutPoint,opts.InPoint);
    xy = [xNode, yReal];
else
    xy = [layerX(layer), yReal];
end
if nargout > 1
    info.crossings = countCrossingsExpanded(esrc, edst, posN, layerN, eSrcOff, eDstOff);
    if opts.PlacementOnly, return; end
    if staggered
        dummyY = zeros(max(N-n,0),1);
        if N > n
            dummyY = y(n+1:N) + szN(n+1:N,2)/2 - yShift;
        end
        [routes,info.routeStats] = simunanju.layout.staggeredRoutes( ...
            n,sz,xNode,yReal,src,dst,outPort,inPort,outY,inY,fwdIdx,chains,dummyY, ...
            opts.OutPoint,opts.InPoint,opts.OutSide,opts.InSide, ...
            'Margin',4,'MinLineDistance',5,'EdgeGap',edgeGap);
    else
        routes = buildRoutes(m, deferred, fwdIdx, chains, layerN, layerX, ...
            gapC, y, szN, outY, inY, layer, yShift, orderN, isDummy);
        if opts.RowSearch
            routes = refineRows(routes, deferred, fwdIdx, chains, layerN, layer, ...
                layerX, gapC, y, szN, outY, inY, yShift, orderN, isDummy);
        end
    end
    % Restore the index contract with coveredRoots/applyRoutes, even for
    % unsorted inputs, repeated connections and a self loop in the middle.
    byEdge = cell(size(e,1),1);
    byEdge(keep) = routes;
    if info.deferredLongEdges>0 || any(~keep)
        % Never draw half of a deferred net over the native router's tree.
        dropped = ~keep; dropped(keep) = deferred & ~back;
        sameNet = ismember(e(:,[1 3]),e(dropped,[1 3]),'rows');
        byEdge(sameNet) = {[]};
    end
    info.routes = reshape(byEdge(inputRow),[],1);
end
end

function x = relieveTerminalBlockers(x,y,sz,src,dst,fsrc,fdst,pout,pin, ...
    outY,inY,outPoint,inPoint)
% A downstream sink can sit directly on the horizontal ray of a longer net.
% Moving that sink just beyond the blocked target removes the detour without
% pushing every output port into a new layer or changing any row coordinate.
% Only sink blocks are moved, only when no rectangle collision is introduced,
% and only when the diagram width grows by a small bounded amount.
n = numel(x);
if n < 3 || isempty(fsrc), return; end
outdeg = accumarray(src(:),1,[n 1]);
width = max(x + sz(:,1));
maxGrowth = max(8,ceil(width*0.06));
margin = 4;
for pass = 1:2
    moved = 0;
    rects = [x, y, x + sz(:,1), y + sz(:,2)];
    for k = 1:numel(fsrc)
        u = fsrc(k); v = fdst(k);
        if u == v, continue; end
        sx = x(u) + portX(outPoint,u,pout(k),sz(u,1));
        sy = y(u) + outY(k);
        dx = x(v) + portX(inPoint,v,pin(k),0);
        dy = y(v) + inY(k);
        if dx <= sx + 8, continue; end
        blockers = find((1:n)' ~= u & (1:n)' ~= v & ...
            outdeg == 0 & rects(:,3) > sx & rects(:,1) < dx & ...
            rects(:,2) < sy & sy < rects(:,4));
        if isempty(blockers), continue; end
        for b = reshape(blockers,1,[])
            nx = dx + margin + 2;
            if x(b) >= nx - 1e-9, continue; end
            nr = [nx, y(b), nx + sz(b,1), y(b) + sz(b,2)];
            other = true(n,1); other(b) = false;
            hit = other & rects(:,1) < nr(3) & nr(1) < rects(:,3) & ...
                rects(:,2) < nr(4) & nr(2) < rects(:,4);
            if any(hit), continue; end
            growth = max(0,nx + sz(b,1) - width);
            if growth > maxGrowth, continue; end
            x(b) = nx; rects(b,:) = nr; width = max(width,nr(3));
            moved = moved + 1;
        end
    end
    if moved == 0, break; end
end
end

function dx = portX(points,node,port,fallback)
dx = fallback;
if isempty(points) || node < 1 || node > numel(points), return; end
p = points{node};
if isempty(p) || port < 1 || port > size(p,1), return; end
if all(isfinite(p(port,:))), dx = p(port,1); end
end

function routes = buildRoutes(m, back, fwdIdx, chains, layerN, layerX, gapC, y, szN, outY, inY, layer, yShift, orderN, isDummy)
% 每条前向边的正交路径。
% 首选“公共 y”：整条边在所有中间列用同一个水平槽，折弯固定 4 个，与跨度无关。
% 只有在该 y 对每个中间列都不压块时才用；否则退回逐列换道（2 折弯/层）。
% 回边留空，由 routeFeedbackLanes 单独走底部通道。
routes = cell(m,1);
fwdMap = zeros(m,1); fwdMap(fwdIdx) = 1:numel(fwdIdx);
byLayer = layerBlocks(orderN, isDummy);
margin = 4;
startNode = zeros(m,1);
endNode = zeros(m,1);
for k = 1:m
    ki = fwdMap(k);
    if ki > 0 && ~isempty(chains{ki})
        startNode(k) = chains{ki}(1);
        endNode(k) = chains{ki}(end);
    end
end
sharedStart = false(m,1);
for k = 1:m
    if startNode(k) == 0, continue; end
    sharedStart(k) = sum(~back & startNode == startNode(k) & ...
        abs(outY - outY(k)) < 1e-9) > 1;
end
% Each source port is one physical net. All of its branches keep the same
% vertical lane, while unrelated nets get distinct lanes in every channel.
edgeGroup = zeros(m,1);
hasRoute = ~back(:) & startNode > 0;
G = 0;
if any(hasRoute)
    [gKey,~,gId] = unique([startNode(hasRoute), round(outY(hasRoute)*1000)],'rows');
    G = size(gKey,1);
    edgeGroup(hasRoute) = gId;
end
L = numel(layerX);
laneByGroup = nan(G,max(L-1,0));
if G > 0 && L > 1
    startLayer = zeros(m,1);
    endLayer = zeros(m,1);
    startLayer(hasRoute) = layer(startNode(hasRoute));
    endLayer(hasRoute) = layer(endNode(hasRoute));
    groupY = zeros(G,1);
    for g = 1:G
        idx = find(edgeGroup == g);
        groupY(g) = median(y(startNode(idx)) + outY(idx) - yShift);
    end
    for c = 1:L-1
        ids = edgeGroup(edgeGroup > 0 & startLayer <= c & endLayer > c);
        ids = unique(ids);
        if isempty(ids), continue; end
        [~,ord] = sortrows([groupY(ids), ids(:)]);
        ids = ids(ord);
        left = layerX(c+1) - gapC(c);
        pos = left + gapC(c) * reshape(1:numel(ids),[],1) / (numel(ids) + 1);
        laneByGroup(ids,c) = pos(:);
    end
end
% Crossing-aware channel choice is quadratic in the edge count; keep it for
% the diagram sizes where it matters and fall back to travel cost when large.
sceneAware = m <= 500;
scene = zeros(0,5);   % x1 y1 x2 y2 net
for k = 1:m
    if back(k), continue; end
    nodes = chains{fwdMap(k)};
    a = nodes(1); b = nodes(end);
    S = [layerX(layer(a)) + szN(a,1), y(a) + outY(k) - yShift];
    D = [layerX(layer(b)), y(b) + inY(k) - yShift];
    la = layer(a); lb = layer(b);
    grp = edgeGroup(k);
    lane0 = nan; laneB = nan;
    if grp > 0
        if la <= size(laneByGroup,2), lane0 = laneByGroup(grp,la); end
        if lb-1 >= 1 && lb-1 <= size(laneByGroup,2), laneB = laneByGroup(grp,lb-1); end
    end
    if ~isfinite(lane0), lane0 = layerX(la+1) - gapC(la)/2; end
    if ~isfinite(laneB), laneB = layerX(lb) - gapC(lb-1)/2; end
    candidates = {};
    clearD = clearAcross(D(2),layer(a)+1,layer(b)-1,byLayer,y,szN,yShift,margin);
    clearS = clearAcross(S(2),layer(a)+1,layer(b)-1,byLayer,y,szN,yShift,margin);
    if clearD
        P = [S;lane0 S(2);lane0 D(2);laneB D(2);D];
        if ~sharedStart, P = simplifyPoly(P); end
        candidates{end+1,1} = cleanPoly(P); %#ok<AGROW>
    end
    if clearS
        P = [S;lane0 S(2);laneB S(2);laneB D(2);D];
        if ~sharedStart, P = simplifyPoly(P); end
        candidates{end+1,1} = cleanPoly(P); %#ok<AGROW>
    end
    if ~sharedStart
        % Simulink permits a one-bend L into either a block edge or a
        % vertical port. Keep the boundary route only when it is clear and
        % later conflict-scoring proves that no other net shares its run.
        if clearD && clearVertical(S(1),S(2),D(2),layer(a), ...
                layerX,byLayer,y,szN,yShift,margin)
            candidates{end+1,1} = cleanPoly([S;S(1) D(2);D]); %#ok<AGROW>
        end
        if clearS && clearVertical(D(1),S(2),D(2),layer(b), ...
                layerX,byLayer,y,szN,yShift,margin)
            candidates{end+1,1} = cleanPoly([S;D(1) S(2);D]); %#ok<AGROW>
        end
    end
    if numel(nodes) > 2
        cand = zeros(numel(nodes)-2,1);
        for j = 2:numel(nodes)-1
            cand(j-1) = y(nodes(j)) + szN(nodes(j),2)/2 - yShift;
        end
        rows = unique([reshape(cand,1,[]), S(2), D(2)],'stable');
        for c = rows
            if ~clearAcross(c, layer(a)+1, layer(b)-1, byLayer, y, szN, yShift, margin)
                continue
            end
            P = [S; lane0, S(2); lane0, c; laneB, c; laneB, D(2); D];
            if ~sharedStart, P = simplifyPoly(P); else, P = cleanPoly(P); end
            candidates{end+1,1} = P; %#ok<AGROW>
        end
    end
    if ~isempty(candidates)
        keep = true(numel(candidates),1);
        for i = 2:numel(candidates)
            for j = 1:i-1
                if isequal(candidates{i},candidates{j})
                    keep(i) = false;
                    break
                end
            end
        end
        candidates = candidates(keep);
        best = 0; bestScore = inf(1,5);
        for j = 1:numel(candidates)
            Q = candidates{j};
            bends = polyBends(Q);
            travel = sum(abs(diff(Q,1,1)),'all');
            if sceneAware
                conflict = conflictLengthWithScene(Q,scene,grp,5);
                score = [conflict > 0.5, countWithScene(Q,scene,grp), ...
                    conflict, bends, travel];
            else
                score = [0, 0, 0, bends, travel];
            end
            if scoreLess(score,bestScore)
                bestScore = score; best = j;
            end
        end
        if best > 0
            routes{k} = candidates{best};
            if sceneAware, scene = [scene; toSeg(routes{k},grp)]; end %#ok<AGROW>
            continue
        end
    end
    tg = zeros(numel(nodes)-1, 2);
    for j = 2:numel(nodes)-1
        d = nodes(j);
        cc = layerN(d)-1;
        lx = layerX(layerN(d)) - gapC(cc)/2;
        if grp > 0 && cc >= 1 && cc <= size(laneByGroup,2) && isfinite(laneByGroup(grp,cc))
            lx = laneByGroup(grp,cc);
        end
        tg(j-1,:) = [lx, y(d) + szN(d,2)/2 - yShift];
    end
    tg(end,:) = [laneB, D(2)];
    P = S; curX = S(1); curY = S(2);
    for t = 1:size(tg,1)
        cx = tg(t,1); ty = tg(t,2);
        if abs(cx - curX) > 1e-9
            P = [P; cx, curY]; curX = cx; %#ok<AGROW>
        end
        if abs(ty - curY) > 1e-9
            P = [P; cx, ty]; curY = ty; %#ok<AGROW>
        end
    end
    P = [P; D]; %#ok<AGROW>
    Q = simplifyPoly(P);
    routes{k} = Q;
    if sceneAware, scene = [scene; toSeg(Q,grp)]; end %#ok<AGROW>
end
end

function Q = cleanPoly(P)
if size(P,1) < 2, Q = P; return; end
Q = P([true;any(abs(diff(P,1,1)) > 1e-9,2)],:);
end

function tf = clearVertical(x, y1, y2, layerIndex, layerX, byLayer, y, ...
    szN, yShift, margin)
tf = true;
if layerIndex < 1 || layerIndex > numel(byLayer), return; end
lo = min(y1,y2); hi = max(y1,y2);
x0 = layerX(layerIndex);
nodes = byLayer{layerIndex};
for k = reshape(nodes,1,[])
    yl = y(k) - yShift;
    if x > x0 + margin && x < x0 + szN(k,1) - margin && ...
            hi > yl + margin && lo < yl + szN(k,2) - margin
        tf = false;
        return
    end
end
end

function n = polyBends(P)
n = 0;
if size(P,1) < 3, return; end
d = diff(P,1,1);
d = d(any(abs(d) > 1e-9,2),:);
if size(d,1) < 2, return; end
u = d(1:end-1,:);
w = d(2:end,:);
cross = abs(u(:,1).*w(:,2) - u(:,2).*w(:,1));
n = nnz(cross > sum(u.*w,2));
end

function tf = scoreLess(a, b)
tf = false;
for i = 1:numel(a)
    if a(i) < b(i) - 1e-9
        tf = true;
        return
    elseif a(i) > b(i) + 1e-9
        return
    end
end
end

function routes = refineRows(routes, back, fwdIdx, chains, layerN, layer, layerX, gapC, ...
        y, szN, outY, inY, yShift, orderN, isDummy)
%REFINEROWS Move each long edge to a row that crosses strictly fewer wires.
%   The starting point is whatever buildRoutes produced, so this stage can only
%   help: a move is accepted only when the EXACT count of proper intersections
%   between this edge's polyline and every other route strictly falls. The row
%   always comes from feasibleRows, which already excludes blocks and the jogs
%   of short edges, so bends stay at 4 and no block is entered.
m = numel(routes);
longs = find(~back(:).' & reshape(~cellfun(@isempty, routes),1,[]));
longs = longs(arrayfun(@(k) size(chains{fwdMapOf(fwdIdx,k)},1) > 2, longs));
if isempty(longs) || m > 200, return; end     % keep the pairwise count small
winLo = min(y - yShift) - 40;
winHi = max(y + szN(:,2) - yShift) + 40;
for pass = 1:2
    moved = 0;
    for k = reshape(longs,1,[])
        ki = fwdMapOf(fwdIdx,k);
        if ki < 1 || ki > numel(chains), continue; end
        nodes = chains{ki};
        a = nodes(1); b = nodes(end);
        S = [layerX(layer(a)) + szN(a,1), y(a) + outY(k) - yShift];
        D = [layerX(layer(b)), y(b) + inY(k) - yShift];
        blocks = zeros(0,2);
        for l = layer(a)+1:layer(b)-1
            nd = orderN{l}; nd = nd(~isDummy(nd));
            for r = reshape(nd,1,[])
                blocks(end+1,:) = [y(r)-yShift-4, y(r)+szN(r,2)-yShift+4]; %#ok<AGROW>
            end
        end
        rows = simunanju.layout.feasibleRows(winLo, winHi, blocks, zeros(0,2), S(2), D(2));
        if isempty(rows), continue; end
        scene = otherSegments(routes, k);
        base = countCross(routes{k}, scene);
        best = routes{k}; bestN = base;
        for r = reshape(rows(1:min(numel(rows),8)),1,[])
            Q = longRowPoly(S, D, r, layer(a), layer(b), layerX, gapC);
            n = countCross(Q, scene);
            if n < bestN, bestN = n; best = Q; end
        end
        if bestN < base
            routes{k} = best; moved = moved + 1;
        end
    end
    if moved == 0, break; end
end
end

function ki = fwdMapOf(fwdIdx,k)
% Position of edge k among the forward edges, or 0 when it is a back edge.
pos = find(fwdIdx == k, 1);
if isempty(pos), ki = 0; else, ki = pos; end
end

function P = longRowPoly(S, D, row, la, lb, layerX, gapC)
cx0 = layerX(la+1) - gapC(la)/2;
cxb = layerX(lb) - gapC(lb-1)/2;
P = simplifyPoly([S; cx0, S(2); cx0, row; cxb, row; cxb, D(2); D]);
end

function S = otherSegments(routes, skip)
S = zeros(0,4);
for k = 1:numel(routes)
    if k == skip, continue; end
    P = routes{k};
    if isempty(P) || size(P,1) < 2, continue; end
    d = diff(P,1,1); idx = find(any(abs(d) > 1e-9,2));
    if isempty(idx), continue; end
    S = [S; P(idx,:), P(idx+1,:)]; %#ok<AGROW>
end
end

function n = countCross(P, scene)
n = 0;
if isempty(P) || isempty(scene) || size(P,1) < 2, return; end
d = diff(P,1,1); idx = find(any(abs(d) > 1e-9,2));
for i = reshape(idx,1,[])
    a = P(i,:); d1 = P(i+1,:) - a;
    lo = min(a, a+d1); hi = max(a, a+d1);
    j = find(max(scene(:,1),scene(:,3)) >= lo(1) & min(scene(:,1),scene(:,3)) <= hi(1) & ...
             max(scene(:,2),scene(:,4)) >= lo(2) & min(scene(:,2),scene(:,4)) <= hi(2));
    for t = reshape(j,1,[])
        b = scene(t,1:2); d2 = scene(t,3:4) - b;
        den = d1(1)*d2(2) - d1(2)*d2(1);
        if den == 0, continue; end
        q = b - a;
        u = (q(1)*d2(2) - q(2)*d2(1))/den;
        v = (q(1)*d1(2) - q(2)*d1(1))/den;
        if u > 0.01 && u < 0.99 && v > 0.01 && v < 0.99, n = n + 1; end
    end
end
end


function gapN = rowGaps(orderN,isDummy,vGap,dg)
gapN = vGap * ones(numel(isDummy),1);
for l = 1:numel(orderN)
    nodes = orderN{l};
    for i = 1:numel(nodes)-1
        if isDummy(nodes(i)) && isDummy(nodes(i+1))
            gapN(nodes(i)) = dg;
        end
    end
end
end

function y = solveRows(orderN,szN,gapN,NinE,NoutE,deltaN,esrc,edst,L,M, ...
    fanGroups,passes)
offN = zeros(size(szN,1),1);
for l = 1:L
    nodes = orderN{l};
    h = szN(nodes,2); g = gapN(nodes);
    offN(nodes) = cumsum([0; h(1:end-1) + g(1:end-1)]);
end
y = offN;
for pass = 1:max(passes,1)
    if M == 0, break; end
    before = y;
    if mod(pass,2) == 1, sweep = 1:L; else, sweep = L:-1:1; end
    for l = sweep
        nodes = orderN{l};
        des = y(nodes);
        for i = 1:numel(nodes)
            v = nodes(i);
            if pass == 1
                a = NinE{v};
                if isempty(a), continue; end
                cand = y(esrc(a)) + deltaN(a);
            else
                if ~isempty(fanGroups{v})
                    ft = inf;
                    for gg = 1:numel(fanGroups{v})
                        candg = y(edst(fanGroups{v}{gg})) - deltaN(fanGroups{v}{gg});
                        ft = min(ft,min(candg));
                    end
                    if isfinite(ft), des(i) = ft; continue; end
                end
                a = NinE{v}; b = NoutE{v};
                cand = [y(esrc(a)) + deltaN(a); y(edst(b)) - deltaN(b)];
            end
            if isempty(cand), continue; end
            if isscalar(cand)
                des(i) = cand;
            else
                des(i) = median(cand);
            end
        end
        if isscalar(nodes)
            y(nodes) = des;
        else
            y(nodes) = pava(des - offN(nodes)) + offN(nodes);
        end
    end
    if pass > 1 && isequal(y, before), break; end
end
end

function [bestOrder,stats] = smallJointOrder(orderN,szN,isDummy,nodeGap,dg, ...
    NinE,NoutE,deltaN,esrc,edst,srcOff,dstOff,fanGroups,layerN,L,M,fwdIdx, ...
    fsrc,fdst,fPort,fOutY,fInY,n,passes)
% Bounded joint search over within-layer permutations for small graphs. A
% beam keeps neutral intermediate swaps alive so a second layer swap can
% eliminate a shared-collector crossing.
N = size(szN,1);
beam = {orderN};
costs = countOrder(orderN);
beamWidth = 16;
for l = 1:L
    nodes = orderN{l}(:);
    k = numel(nodes);
    if k < 2
        continue
    end
    if k <= 5
        choices = num2cell(perms(nodes),2);
    else
        choices = {nodes};
        for i = 1:k-1
            q = nodes; q([i i+1]) = q([i+1 i]); choices{end+1,1} = q; %#ok<AGROW>
        end
    end
    nextBeam = {};
    nextCosts = inf(0,1);
    keys = strings(0,1);
    for b = 1:numel(beam)
        base = beam{b};
        for p = 1:numel(choices)
            cand = base;
            cand{l} = reshape(choices{p},[],1);
            key = orderKey(cand);
            if any(keys == key)
                continue
            end
            keys(end+1,1) = key; %#ok<AGROW>
            nextBeam{end+1,1} = cand; %#ok<AGROW>
            nextCosts(end+1,1) = countOrder(cand); %#ok<AGROW>
        end
    end
    [~,ord] = sort(nextCosts);
    keep = ord(1:min(beamWidth,numel(ord)));
    beam = nextBeam(keep).';
    costs = nextCosts(keep);
    if numel(beam) == 1 && costs(1) == costs(1)
        % Continue: later layers can still make the sole state optimal.
    end
end
bestOrder = orderN;
bestScore = rowScore(orderN);
for b = 1:numel(beam)
    cand = beam{b};
    sc = rowScore(cand);
    if scoreLess(sc,bestScore)
        bestOrder = cand;
        bestScore = sc;
    end
end
stats = struct('beamWidth',beamWidth,'finalStates',numel(beam), ...
    'bestCrossings',bestScore(1),'bestRowScore',bestScore);

    function key = orderKey(O)
        key = strjoin(cellfun(@(v) mat2str(v(:).'),O,'UniformOutput',false),'|');
    end
    function c = countOrder(O)
        pos = zeros(N,1);
        for ll = 1:L, pos(O{ll}) = 1:numel(O{ll}); end
        c = countCrossingsExpanded(esrc,edst,pos,layerN,srcOff,dstOff);
    end
    function sc = rowScore(O)
        cg = rowGaps(O,isDummy,nodeGap,dg);
        cy = solveRows(O,szN,cg,NinE,NoutE,deltaN,esrc,edst,L,M, ...
            fanGroups,passes);
        sc = rowOrderCost(cy,szN,esrc,edst,srcOff,dstOff,O, ...
            fsrc,fdst,fPort,fOutY,fInY,n);
    end
end

function [bestOrder,bestY,bestGap,stats] = optimizeRowOrder(orderN,y,gapN, ...
    szN,isDummy,vGap,dg,NinE,NoutE,deltaN,esrc,edst,srcOff,dstOff, ...
    fanGroups,layerN,L,M,fwdIdx,fsrc,fdst,fPort,fOutY,fInY,n,passes)
bestOrder = orderN; bestY = y; bestGap = gapN;
bestCost = rowOrderCost(bestY,szN,esrc,edst,srcOff,dstOff,orderN, ...
    fsrc,fdst,fPort,fOutY,fInY,n);
stats = struct('evaluated',0,'accepted',0,'before',bestCost,'after',bestCost);
maxSweeps = 3;
if numel(isDummy) > 60, maxSweeps = 1; end
for sweep = 1:maxSweeps
    improved = false;
    for l = 1:L
        k = numel(bestOrder{l});
        for i = 1:k-1
            cand = bestOrder;
            cand{l}([i i+1]) = cand{l}([i+1 i]);
            cg = rowGaps(cand,isDummy,vGap,dg);
            cy = solveRows(cand,szN,cg,NinE,NoutE,deltaN,esrc,edst,L,M, ...
                fanGroups,passes);
            cc = rowOrderCost(cy,szN,esrc,edst,srcOff,dstOff,cand, ...
                fsrc,fdst,fPort,fOutY,fInY,n);
            stats.evaluated = stats.evaluated + 1;
            if scoreLess(cc,bestCost)
                bestOrder = cand; bestY = cy; bestGap = cg; bestCost = cc;
                stats.accepted = stats.accepted + 1;
                improved = true;
            end
        end
    end
    if ~improved, break; end
end
stats.after = bestCost;
end

function c = rowOrderCost(y,szN,esrc,edst,srcOff,dstOff,order,fsrc,fdst, ...
    fPort,fOutY,fInY,n)
esrc = esrc(:); edst = edst(:); srcOff = srcOff(:); dstOff = dstOff(:);
posN = zeros(size(szN,1),1);
for l = 1:numel(order)
    posN(order{l}) = 1:numel(order{l});
end
% countCrossingsExpanded needs layer ranks; recover them from order itself.
layerN = zeros(size(szN,1),1);
for l = 1:numel(order), layerN(order{l}) = l; end
cross = countCrossingsExpanded(esrc,edst,posN,layerN,srcOff,dstOff);
yR = y(1:n);
srcRow = yR(fsrc(:)) + fOutY(:);
dstRow = yR(fdst(:)) + fInY(:);
dy = abs(dstRow-srcRow);
bent = nnz(dy > 0.5);
[~,~,gid] = unique([fsrc(:),fPort(:)],'rows');
straddle = 0;
for g = 1:max([0;gid])
    ids = find(gid == g);
    if numel(ids) < 2, continue; end
    sy = srcRow(ids(1)); ty = dstRow(ids);
    if any(ty < sy-0.5) && any(ty > sy+0.5)
        straddle = straddle + 1;
    end
end
height = max(yR + szN(1:n,2)) - min(yR);
c = [cross, bent + 3*straddle, sum(dy), height];
end

function [y,count] = polishRows(y, orderN, szN, gapN, deltaN, setsIn, setsOut, ...
    esrc, edst, n)
% Shift a real node inside its layer to align incident ports. Both incoming
% and outgoing edges participate: sources otherwise never move, leaving
% avoidable doglegs at collectors and output ports. Each accepted move keeps
% the layer order/gaps and strictly lowers that node's total port-row error.
maxShift = 32;
count = 0;
baseLo = min(y(1:n));
baseHi = max(y(1:n)+szN(1:n,2));
for pass = 1:6
    moved = 0;
    for l = 1:numel(orderN)
        nodes = orderN{l};
        if mod(pass,2), idx = 1:numel(nodes); else, idx = numel(nodes):-1:1; end
        for i = idx
            v = nodes(i);
            if v > n, continue; end            % never move a dummy
            a = setsIn{v};
            b = setsOut{v};
            if isempty(a) && isempty(b), continue; end
            targets = [y(esrc(a)) + deltaN(a); y(edst(b)) - deltaN(b)];
            curBent = nnz(abs(targets - y(v)) > 0.5);
            curErr = sum(abs(targets - y(v)));
            if curBent == 0, continue; end
            best = 0; bestBent = curBent; bestErr = curErr;
            for t = reshape(targets,1,[])
                d = t - y(v);
                if abs(d) < 0.5 || abs(d) > maxShift, continue; end
                ny = y(v) + d;
                if ny < baseLo - 8 || ny + szN(v,2) > baseHi + 8, continue; end
                if ~fitsLayer(ny, i, nodes, y, szN, gapN), continue; end
                nc = nnz(abs(targets - ny) > 0.5);
                ne = sum(abs(targets - ny));
                if nc < curBent && (nc < bestBent || (nc == bestBent && ne < bestErr - 1e-9))
                    bestBent = nc; bestErr = ne; best = d;
                end
            end
            if best ~= 0
                y(v) = y(v) + best;
                count = count + 1;
                moved = moved + 1;
            end
        end
    end
    if moved == 0, break; end
end
end

function tf = fitsLayer(ny, i, nodes, y, szN, gapN)
% Layer order with minimum gaps, both neighbours unchanged.
tf = false;
if i > 1
    p = nodes(i-1);
    if ny < y(p) + szN(p,2) + gapN(p), return; end
end
if i < numel(nodes)
    nx = nodes(i+1);
    if y(nx) < ny + szN(nodes(i),2) + gapN(nodes(i)), return; end
end
tf = true;
end

function E = toSeg(P, net)
E = zeros(0,5);
if size(P,1) < 2, return; end
d = diff(P,1,1); idx = find(any(abs(d) > 1e-9,2));
if isempty(idx), return; end
E = [P(idx,:), P(idx+1,:), repmat(net,numel(idx),1)];
end

function n = countWithScene(P, scene, net)
% Proper intersections between this polyline and already-routed nets.
n = 0;
if isempty(scene) || size(P,1) < 2, return; end
E = toSeg(P, net);
for i = 1:size(E,1)
    a = E(i,1:2); d1 = E(i,3:4) - a;
    lo = min(E(i,1:2),E(i,3:4)); hi = max(E(i,1:2),E(i,3:4));
    j = find(scene(:,5) ~= net & ...
        max(scene(:,1),scene(:,3)) >= lo(1) & min(scene(:,1),scene(:,3)) <= hi(1) & ...
        max(scene(:,2),scene(:,4)) >= lo(2) & min(scene(:,2),scene(:,4)) <= hi(2));
    for t = reshape(j,1,[])
        b = scene(t,1:2); d2 = scene(t,3:4) - b;
        den = d1(1)*d2(2) - d1(2)*d2(1);
        if den == 0, continue; end
        q = b - a;
        u = (q(1)*d2(2) - q(2)*d2(1))/den;
        v = (q(1)*d1(2) - q(2)*d1(1))/den;
        if u > 0.01 && u < 0.99 && v > 0.01 && v < 0.99, n = n + 1; end
    end
end
end

function total = conflictLengthWithScene(P, scene, net, minDist)
% Parallel overlap closer than minDist with another physical signal net.
% Mirrors layoutMetrics' line-line distance definition so the router does
% not trade a crossing for an invisible overlap or near-parallel run.
total = 0;
if isempty(P) || isempty(scene) || size(P,1) < 2, return; end
E = toSeg(P,net);
tol = 0.5;
for i = 1:size(E,1)
    d = E(i,3:4) - E(i,1:2);
    if abs(d(2)) <= tol
        j = find(scene(:,5) ~= net & ...
            abs(scene(:,4)-scene(:,2)) <= tol & ...
            abs(scene(:,2)-E(i,2)) < minDist);
        if isempty(j), continue; end
        lo = max(min(E(i,1),E(i,3)),min(scene(j,1),scene(j,3)));
        hi = min(max(E(i,1),E(i,3)),max(scene(j,1),scene(j,3)));
        ov = hi - lo;
        total = total + sum(ov(ov > tol));
    elseif abs(d(1)) <= tol
        j = find(scene(:,5) ~= net & ...
            abs(scene(:,3)-scene(:,1)) <= tol & ...
            abs(scene(:,1)-E(i,1)) < minDist);
        if isempty(j), continue; end
        lo = max(min(E(i,2),E(i,4)),min(scene(j,2),scene(j,4)));
        hi = min(max(E(i,2),E(i,4)),max(scene(j,2),scene(j,4)));
        ov = hi - lo;
        total = total + sum(ov(ov > tol));
    end
end
end

function byLayer = layerBlocks(orderN, isDummy)
% Real (non-dummy) node indices per layer, for clearance tests.
byLayer = cell(numel(orderN),1);
for l = 1:numel(orderN)
    byLayer{l} = orderN{l}(~isDummy(orderN{l}));
end
end

function tf = clearAcross(yv, l1, l2, byLayer, y, szN, yShift, margin)
% Is a horizontal run at yv free of real blocks in every layer l1..l2?
tf = true;
for l = max(l1,1):min(l2,numel(byLayer))
    for r = reshape(byLayer{l},1,[])
        top = y(r) - yShift - margin;
        bot = y(r) + szN(r,2) - yShift + margin;
        if yv > top && yv < bot, tf = false; return; end
    end
end
end

function Q = simplifyPoly(P)
% 去掉重复点与共线中间点，保留正交折线形状。
keep = true(size(P,1),1);
for i = 2:size(P,1)
    if all(abs(P(i,:) - P(i-1,:)) < 1e-9), keep(i) = false; end
end
P = P(keep,:);
if size(P,1) < 3, Q = P; return; end
keep = true(size(P,1),1);
for i = 2:size(P,1)-1
    u = P(i,:) - P(i-1,:); v = P(i+1,:) - P(i,:);
    if abs(u(1)*v(2) - u(2)*v(1)) < 1e-9 && (u*v') > 0
        keep(i) = false;
    end
end
Q = P(keep,:);
end

% ======================================================================
function [back, finish] = feedbackEdgeSet(src, dst, n, starts)
% Find a small feedback arc set per strongly connected component. Exact
% ordering is cheap for the component sizes where cycles usually occur; the
% source/sink peeling fallback keeps large diagrams bounded.
m = numel(src);
back = false(m,1);
if m == 0 || n == 0
    finish = (1:n)';
    return
end
comp = sccLabels(src,dst,n);
for c = 1:max(comp)
    nodes = find(comp == c);
    if numel(nodes) < 2, continue; end
    if numel(nodes) <= 12
        pos = exactFeedbackOrder(nodes,src,dst,n);
    else
        pos = greedyFeedbackOrder(nodes,src,dst,n);
    end
    hits = comp(src) == c & comp(dst) == c;
    back(hits) = pos(src(hits)) > pos(dst(hits));
end
topo = topoOrder(src,dst,back,n,starts);
finish = flipud(topo(:));
end

function comp = sccLabels(src, dst, n)
out = groupRows(src,dst,n);
in = groupRows(dst,src,n);
seen = false(n,1);
order = zeros(n,1);
count = 0;
for s = 1:n
    if seen(s), continue; end
    seen(s) = true;
    stackNode = s;
    stackNext = 1;
    while ~isempty(stackNode)
        v = stackNode(end);
        idx = stackNext(end);
        if idx <= numel(out{v})
            u = out{v}(idx);
            stackNext(end) = idx + 1;
            if ~seen(u)
                seen(u) = true;
                stackNode(end+1,1) = u; %#ok<AGROW>
                stackNext(end+1,1) = 1; %#ok<AGROW>
            end
        else
            count = count + 1;
            order(count) = v;
            stackNode = stackNode(1:end-1); stackNode = stackNode(:);
            stackNext = stackNext(1:end-1); stackNext = stackNext(:);
        end
    end
end
comp = zeros(n,1);
nextComp = 0;
for k = n:-1:1
    s = order(k);
    if comp(s) ~= 0, continue; end
    nextComp = nextComp + 1;
    comp(s) = nextComp;
    stack = s;
    while ~isempty(stack)
        v = stack(end); stack = stack(1:end-1); stack = stack(:);
        nb = in{v};
        for j = 1:numel(nb)
            u = nb(j);
            if comp(u) == 0
                comp(u) = nextComp;
                stack(end+1,1) = u; %#ok<AGROW>
            end
        end
    end
end
end

function pos = exactFeedbackOrder(nodes, src, dst, n)
% Minimize the number of backward edges, then prefer reversing edges whose
% source has higher in-degree than out-degree. The secondary rule breaks
% cycle rotations at the natural late-stage feedback source.
nodes = nodes(:);
k = numel(nodes);
loc = zeros(n,1);
loc(nodes) = 1:k;
W = zeros(k,k);
hit = loc(src) > 0 & loc(dst) > 0;
a = loc(src(hit));
b = loc(dst(hit));
for e = 1:numel(a)
    W(a(e),b(e)) = W(a(e),b(e)) + 1;
end
balance = sum(W,1)' - sum(W,2);
states = bitshift(1,k);
paid = zeros(k,states);
rest = zeros(states,1);
bitIndex = zeros(states,1);
for mask = 1:states-1
    reduced = bitand(mask,mask-1);
    rest(mask+1) = reduced;
    bitIndex(mask+1) = round(log2(mask - reduced)) + 1;
end
for j = 1:k
    row = W(j,:);
    vals = zeros(states,1);
    for mask = 1:states-1
        vals(mask+1) = vals(rest(mask+1)+1) + row(bitIndex(mask+1));
    end
    paid(j,:) = vals';
end
costCount = inf(states,1);
costBalance = inf(states,1);
parentMask = zeros(states,1);
parentVertex = zeros(states,1);
costCount(1) = 0;
costBalance(1) = 0;
for mask = 0:states-1
    base = mask + 1;
    if ~isfinite(costCount(base)), continue; end
    for j = 1:k
        bit = bitshift(1,j-1);
        if bitand(mask,bit), continue; end
        cnt = paid(j,base);
        nextMask = bitor(mask,bit);
        next = nextMask + 1;
        nextCount = costCount(base) + cnt;
        nextBalance = costBalance(base) - cnt*balance(j);
        if nextCount < costCount(next) || ...
                (nextCount == costCount(next) && nextBalance < costBalance(next))
            costCount(next) = nextCount;
            costBalance(next) = nextBalance;
            parentMask(next) = mask;
            parentVertex(next) = j;
        end
    end
end
order = zeros(k,1);
mask = states - 1;
at = k;
while mask > 0
    idx = mask + 1;
    j = parentVertex(idx);
    order(at) = j;
    at = at - 1;
    mask = parentMask(idx);
end
pos = zeros(n,1);
pos(nodes(order)) = 1:k;
end

function pos = greedyFeedbackOrder(nodes, src, dst, n)
% Eades-style source/sink peeling for large components.
nodes = nodes(:);
k = numel(nodes);
loc = zeros(n,1);
loc(nodes) = 1:k;
W = zeros(k,k);
hit = loc(src) > 0 & loc(dst) > 0;
a = loc(src(hit));
b = loc(dst(hit));
for e = 1:numel(a)
    W(a(e),b(e)) = W(a(e),b(e)) + 1;
end
outDeg = sum(W,2);
inDeg = sum(W,1)';
active = true(k,1);
left = zeros(0,1);
right = zeros(0,1);
while any(active)
    sinks = find(active & outDeg == 0);
    if ~isempty(sinks)
        v = sinks(1);
        right = [v; right]; %#ok<AGROW>
        active(v) = false;
        pred = find(active & W(:,v) > 0);
        for p = pred.'
            outDeg(p) = outDeg(p) - W(p,v);
        end
        continue
    end
    sources = find(active & inDeg == 0);
    if ~isempty(sources)
        v = sources(1);
        left(end+1,1) = v; %#ok<AGROW>
        active(v) = false;
        succ = find(active & W(v,:) > 0);
        for q = succ.'
            inDeg(q) = inDeg(q) - W(v,q);
        end
        continue
    end
    candidates = find(active);
    [~,ix] = max(outDeg(candidates) - inDeg(candidates));
    v = candidates(ix);
    left(end+1,1) = v; %#ok<AGROW>
    active(v) = false;
    pred = find(active & W(:,v) > 0);
    for p = pred.'
        outDeg(p) = outDeg(p) - W(p,v);
    end
    succ = find(active & W(v,:) > 0);
    for q = succ.'
        inDeg(q) = inDeg(q) - W(v,q);
    end
end
order = [left; right];
pos = zeros(n,1);
pos(nodes(order)) = 1:k;
end

function topo = topoOrder(src, dst, back, n, starts)
fwd = ~back;
outEdges = groupRows(src(fwd), find(fwd), n);
indeg = accumarray(dst(fwd),1,[n 1]);
priority = inf(n,1);
for k = 1:numel(starts)
    s = starts(k);
    if priority(s) == inf, priority(s) = k; end
end
ready = find(indeg == 0);
if ~isempty(ready)
    [~,ix] = sortrows([priority(ready), ready]);
    ready = ready(ix);
end
ready = ready(:);
topo = zeros(n,1);
at = 0;
while ~isempty(ready)
    v = ready(1);
    ready = ready(2:end); ready = ready(:);
    at = at + 1;
    topo(at) = v;
    nb = dst(outEdges{v});
    for j = 1:numel(nb)
        u = nb(j);
        indeg(u) = indeg(u) - 1;
        if indeg(u) == 0
            ready(end+1,1) = u; %#ok<AGROW>
        end
    end
end
if at < n
    rest = find(~ismember(1:n,topo(1:at)));
    topo(at+1:n) = rest;
end
end

% ======================================================================
function orderN = transposePass(orderN, outE, inE, esrc, edst, posN, ...
    layerN, L, eSrcOff, eDstOff)
% 相邻交换：若交换后局部交叉严格下降则接受。每层最多扫两遍。
for l = 1:L
    nodes = orderN{l};
    if numel(nodes) < 2, continue; end
    for sweep = 1:2
        improved = false;
        for i = 1:numel(nodes)-1
            a = nodes(i); b = nodes(i+1);
            c0 = localCross(a,b,outE,inE,esrc,edst,posN,layerN, ...
                eSrcOff,eDstOff);
            posN(a) = i+1; posN(b) = i;
            c1 = localCross(a,b,outE,inE,esrc,edst,posN,layerN, ...
                eSrcOff,eDstOff);
            if c1 < c0
                nodes([i i+1]) = [b a];
                improved = true;
            else
                posN(a) = i; posN(b) = i+1;
            end
        end
        if ~improved, break; end
    end
    orderN{l} = nodes;
end
end

function c = localCross(a,b,outE,inE,esrc,edst,posN,layerN, ...
    eSrcOff,eDstOff)
% 只统计与 a、b 相连、且位于同一层对的边对之间的交叉。
c = 0;
ka = [outE{a}; inE{a}]; kb = [outE{b}; inE{b}];
for i = 1:numel(ka)
    e1 = ka(i); u1 = esrc(e1); v1 = edst(e1);
    for j = 1:numel(kb)
        e2 = kb(j); u2 = esrc(e2); v2 = edst(e2);
        if e1 == e2, continue; end
        if layerN(u1) ~= layerN(u2), continue; end
        if layerN(v1) ~= layerN(v2), continue; end
        cs = compareEndpoint(posN(u1), eSrcOff(e1), posN(u2), eSrcOff(e2));
        ct = compareEndpoint(posN(v1), eDstOff(e1), posN(v2), eDstOff(e2));
        if cs * ct < 0
            c = c + 1;
        end
    end
end
end

function c = compareEndpoint(p1, o1, p2, o2)
if p1 < p2, c = -1; return; end
if p1 > p2, c = 1; return; end
if o1 < o2 - 1e-9, c = -1; return; end
if o1 > o2 + 1e-9, c = 1; return; end
c = 0;
end

function c = countCrossingsExpanded(esrc, edst, posN, layerN, ...
    eSrcOff, eDstOff)
% 展开图上所有边都相邻。层内位置每层独立编号，必须按源层分组后再数逆序，
% 否则不同层对的边会混排，得到错误的交叉数。
c = 0;
if isempty(esrc), return; end
srcLayer = layerN(esrc);
pairs = sortrows([srcLayer, posN(esrc), eSrcOff, posN(edst), eDstOff]);
bounds = [1; find(diff(pairs(:,1))) + 1; size(pairs,1) + 1];
for b = 1:numel(bounds)-1
    sub = pairs(bounds(b):bounds(b+1)-1,:);
    if size(sub,1) < 2, continue; end
    % Equal source rows are one physical pin/branch. Count only strictly
    % ordered source rows; target rows use the same rule, so edges sharing a
    % pin or a target port are never charged as a crossing.
    same = ~any(abs(diff(sub(:,2:3),1,1)) > 1e-9,2);
    group = cumsum([true; ~same]);
    [~,~,tgt] = unique(sub(:,4:5),'rows');
    width = max(tgt); tree = zeros(width + 1,1);
    inserted = 0; i = 1; nrows = size(sub,1);
    while i <= nrows
        j = i;
        while j < nrows && group(j+1) == group(i), j = j + 1; end
        for k = i:j
            t = tgt(k); le = 0;
            while t > 0
                le = le + tree(t); t = bitand(t, t - 1);
            end
            c = c + inserted - le;
        end
        for k = i:j
            t = tgt(k);
            while t <= width
                tree(t) = tree(t) + 1; t = bitor(t, t - 1) + 1;
            end
        end
        inserted = inserted + j - i + 1;
        i = j + 1;
    end
end
end

% ======================================================================
function [y, counts] = edgeOffsets(height, node, port, counts, offsets, side)
% 非空偏移表描述该块的全部该类端口；个别未知读数可为 NaN。
n = numel(height);
explicit = ~isempty(counts);
if explicit && (~isvector(counts) || numel(counts) ~= n)
    error('simunanju:layout:PortCounts', 'N%s must have one entry per block.', side);
end
if ~isempty(offsets) && (~isvector(offsets) || numel(offsets) ~= n)
    error('simunanju:layout:PortOffsets', '%sOffset must have one cell per block.', side);
end
used = zeros(n,1);
if ~isempty(node), used = accumarray(node, port, [n 1], @max); end
if explicit, counts = counts(:); else, counts = used; end
for k = 1:numel(offsets)
    v = offsets{k};
    if ~isnumeric(v) || ~isreal(v) || (~isempty(v) && ~isvector(v)) || any(isinf(v(:)))
        error('simunanju:layout:PortOffsets', '%sOffset{%d} must be a real pixel vector (NaN allowed).', side, k);
    end
    if isempty(v), continue; end
    if explicit && counts(k) ~= numel(v)
        error('simunanju:layout:PortOffsets', '%sOffset{%d} disagrees with N%s.', side, k, side);
    end
    counts(k) = numel(v);
end
if any(used > counts)
    error('simunanju:layout:PortIndex', 'An edge exceeds its block''s %s port count.', side);
end
y = height(node) .* (port ./ (counts(node) + 1));
if isempty(offsets), return; end
for i = 1:numel(node)
    v = offsets{node(i)};
    if ~isempty(v) && ~isnan(v(port(i))), y(i) = v(port(i)); end
end
end

function groups = groupRows(key, values, n)
% 一次分组，保留同组原序；避免每一层重新扫描所有节点。
groups = repmat({zeros(0,1)}, n, 1);
if isempty(key), return; end
[key, ix] = sort(key);
first = [1; find(diff(key)) + 1];
lengths = diff([first; numel(key) + 1]);
groups(key(first)) = mat2cell(values(ix), lengths, 1);
end

% ======================================================================
function z = pava(y)
% 非降保序回归（最小二乘，等权重块合并）
n = numel(y);
vals = zeros(n,1); cnt = zeros(n,1); top = 0;
for i = 1:n
    top = top + 1;
    vals(top) = y(i); cnt(top) = 1;
    while top > 1 && vals(top-1) > vals(top)
        w = cnt(top-1) + cnt(top);
        vals(top-1) = (vals(top-1)*cnt(top-1) + vals(top)*cnt(top)) / w;
        cnt(top-1) = w;
        top = top - 1;
    end
end
z = zeros(n,1); k = 0;
for i = 1:top
    z(k+1:k+cnt(i)) = vals(i);
    k = k + cnt(i);
end
end
