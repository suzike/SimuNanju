function [xy, info] = layeredLayoutClassic(n, sz, edges, opts)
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
    opts.RootNodes double {mustBeInteger,mustBePositive} = []
    opts.DummyGap (1,1) double {mustBeReal,mustBeFinite} = -1   % <0 = auto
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
end

if n == 0 && isequal(size(sz), [0 0]), sz = zeros(0,2); end
if ~isequal(size(sz), [n 2])
    error('simunanju:layout:Size', 'sz must be n-by-2 [width height].');
end
if isequal(size(edges), [0 0]), edges = zeros(0,4); end
if size(edges,2) == 2
    edges = [edges, ones(size(edges,1),2)];
elseif size(edges,2) ~= 4
    error('simunanju:layout:Edges', 'edges must have 2 or 4 columns.');
end
roots = opts.RootNodes;
if (~isempty(roots) && ~isvector(roots)) || any(roots(:) > n) || any(edges(:,1:2) > n, 'all') || ...
        any(opts.InputAnchors(:,1)>n) || any(opts.OutputAnchors(:,1)>n)
    error('simunanju:layout:NodeIndex', 'Edge endpoints, roots and anchored nodes must index 1:n.');
end

% 保留物理方向与两端端口；自环不约束层次，但端口编号仍须合法。
[e,~,inputRow] = unique(edges, 'rows');
outY = edgeOffsets(sz(:,2), e(:,1), e(:,3), opts.NOut, opts.OutOffset, 'Out');
[inY, nin] = edgeOffsets(sz(:,2), e(:,2), e(:,4), opts.NIn, opts.InOffset, 'In');
keep = e(:,1) ~= e(:,2);
src = e(keep,1); dst = e(keep,2); inPort = e(keep,4);
outY = outY(keep); inY = inY(keep);
m = numel(src);
xy = zeros(n,2);
info = struct('layers', 0, 'reversedEdges', 0, 'crossings', 0, 'dummies', 0, ...
    'requestedDummies',0, 'deferredLongEdges',0, 'balancedLayers', 0, 'polishedRows', 0);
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
color = zeros(n,1); back = false(m,1);
stack = zeros(n,1); cursor = ones(n,1); finish = zeros(n,1); done = 0;
for s = starts'
    if color(s) ~= 0, continue; end
    depth = 1; stack(depth) = s; color(s) = 1;
    while depth > 0
        v = stack(depth);
        if cursor(v) > numel(outE{v})
            color(v) = 2; done = done + 1; finish(done) = v;
            depth = depth - 1;
            continue
        end
        k = outE{v}(cursor(v)); cursor(v) = cursor(v) + 1;
        u = dst(k);
        if color(u) == 0
            depth = depth + 1; stack(depth) = u; color(u) = 1;
        elseif color(u) == 1
            back(k) = true;
        end
    end
end
info.reversedEdges = nnz(back);

% ---------------- 2. 沿非回边分层（DFS 逆完成序即拓扑序） ----------------
fwdOut = outE; fwdIn = inE;
if any(back)
    fwdOut = groupRows(src(~back), edgeIds(~back), n);
    fwdIn  = groupRows(dst(~back), edgeIds(~back), n);
end
layer = ones(n,1);
for t = n:-1:1
    v = finish(t);
    nb = dst(fwdOut{v});
    if ~isempty(nb), layer(nb) = max(layer(nb), layer(v) + 1); end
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
info.layers = L;

% ---------------- 3. 展开长边：插入 dummy 节点 ----------------
% 每条跨 span>1 的前向边变成 span 段相邻边。dummy 参与排序与坐标分配，
% 使长边不再绕过中间层；回边保持原样（只用于对齐，不参与分层排序）。
% Price expansion BEFORE allocating chains. The original DAG still fixes all
% ranks. Under pressure retain the most edges per dummy, never half a chain.
deferred = back;
extra = max(0,layer(dst)-layer(src)-1);
extra(back) = 0;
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
for l = 1:L
    nodes = orderN{l};
    [~, ix] = sortrows([isDummy(nodes), nodes]);
    orderN{l} = nodes(ix);
    posN(orderN{l}) = 1:numel(nodes);
end
% 重心用“上一轮的实际 y 估计”而非纯序号：块高不同，序号重心会偏。
% 初始 y 用层内堆叠，之后每轮用上一轮坐标刷新。
yEst = zeros(N,1);
for l = 1:L
    nodes = orderN{l};
    yEst(nodes) = cumsum([0; szN(nodes(1:end-1),2) + opts.VGap]);
end
bestOrder = orderN; bestCross = inf;
deltaN = eSrcOff - eDstOff;   % y(dst) = y(src) + deltaN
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
                bc(i) = median(yEst(peer(k)) + szN(peer(k),2)/2 + sgn*deltaN(k));
            end
        end
        [~, ix] = sort(bc);   % 稳定排序：相同重心保留上一轮顺序
        orderN{l} = nodes(ix);
        posN(orderN{l}) = 1:numel(nodes);
        % 刷新本层 y 估计，供下一层重心使用
        yEst(orderN{l}) = cumsum([0; szN(orderN{l}(1:end-1),2) + opts.VGap]);
    end
    if opts.Transpose
        orderN = transposePass(orderN, NoutE, NinE, esrc, edst, posN, layerN, L);
        for l = 1:L, posN(orderN{l}) = 1:numel(orderN{l}); end
    end
    c = countCrossingsExpanded(esrc, edst, posN, layerN);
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

% ---------------- 5. x 坐标：层宽 + 通道 ----------------
maxW = accumarray(layerN, szN(:,1), [L 1], @max);
layerX = cumsum([0; maxW(1:end-1,1) + opts.HGap]);

% ---------------- 6. y 坐标：端口对齐的保序回归 ----------------
% dummy 之间用较小间距，避免多条长边被无谓撑开。
dg = opts.DummyGap;
if dg < 0, dg = max(6, opts.VGap/4); end
gapN = opts.VGap * ones(N,1);
for l = 1:L
    nodes = orderN{l};
    for i = 1:numel(nodes)-1
        if isDummy(nodes(i)) && isDummy(nodes(i+1))
            gapN(nodes(i)) = dg;
        end
    end
end
% 每层的最小前缀偏移（含 dummy 小间距）
offN = zeros(N,1);
for l = 1:L
    nodes = orderN{l};
    h = szN(nodes,2); g = gapN(nodes);
    offN(nodes) = cumsum([0; h(1:end-1) + g(1:end-1)]);
end
y = offN;
for pass = 1:max(opts.SmoothPasses,1)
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
            % 保序回归：约束 y(i+1) >= y(i) + h_i + gap_i
            y(nodes) = pava(des - offN(nodes)) + offN(nodes);
        end
    end
    if pass > 1 && isequal(y, before), break; end
end
% ---- 6b. 端口行微调 ----
% PAVA minimises deviation but does not guarantee that connected ports end up
% on the same row. A leftover few pixels forces two extra bends on that wire
% AND makes it cut through the verticals of other nets in the gap. Inside a
% layer the order and the minimum gaps are explicit here, so one small shift
% can be accepted or rejected exactly.
polished = 0;
if opts.PortRows
    [y,polished] = polishRows(y, orderN, szN, gapN, deltaN, NinE, esrc, n);
end
info.polishedRows = polished;

yShift = min(y(1:n));
xy = [layerX(layer), y(1:n) - yShift];
if nargout > 1
    info.crossings = countCrossingsExpanded(esrc, edst, posN, layerN);
    if opts.PlacementOnly, return; end
    routes = buildRoutes(m, deferred, fwdIdx, chains, layerN, layerX, ...
        opts.HGap, y, szN, outY, inY, layer, yShift, orderN, isDummy);
    if opts.RowSearch
        routes = refineRows(routes, deferred, fwdIdx, chains, layerN, layer, ...
            layerX, opts.HGap, y, szN, outY, inY, yShift, orderN, isDummy);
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

function routes = buildRoutes(m, back, fwdIdx, chains, layerN, layerX, HGap, y, szN, outY, inY, layer, yShift, orderN, isDummy)
% 每条前向边的正交路径。
% 首选“公共 y”：整条边在所有中间列用同一个水平槽，折弯固定 4 个，与跨度无关。
% 只有在该 y 对每个中间列都不压块时才用；否则退回逐列换道（2 折弯/层）。
% 回边留空，由 routeFeedbackLanes 单独走底部通道。
routes = cell(m,1);
fwdMap = zeros(m,1); fwdMap(fwdIdx) = 1:numel(fwdIdx);
byLayer = layerBlocks(orderN, isDummy);
margin = 4;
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
    cx0 = layerX(layer(a)+1) - HGap/2;
    cxb = layerX(layer(b)) - HGap/2;
    loY = min(S(2),D(2)); hiY = max(S(2),D(2));
    if numel(nodes) > 2
        cand = zeros(numel(nodes)-2,1);
        for j = 2:numel(nodes)-1
            cand(j-1) = y(nodes(j)) + szN(nodes(j),2)/2 - yShift;
        end
        % Repeated dummy rows give exactly the same path and collision cost.
        % Preserve encounter order for ties, including when every row is equal.
        cand = unique(cand,'stable');
        best = NaN; bestCost = inf;
        for c = reshape(cand,1,[])
            if ~clearAcross(c, layer(a)+1, layer(b)-1, byLayer, y, szN, yShift, margin), continue; end
            P = [S; cx0, S(2); cx0, c; cxb, c; cxb, D(2); D];
            travel = abs(S(2)-c) + abs(D(2)-c);
            if sceneAware
                crossed = countWithScene(simplifyPoly(P), scene, k);
                cost = crossed*1e4 + travel;   % one crossing outweighs any detour
            else
                cost = travel;
            end
            if cost < bestCost, bestCost = cost; best = c; end
        end
        if ~isnan(best)
            Q = simplifyPoly([S; cx0, S(2); cx0, best; cxb, best; cxb, D(2); D]);
            routes{k} = Q;
            if sceneAware, scene = [scene; toSeg(Q,k)]; end %#ok<AGROW>
            continue
        end
    end
    tg = zeros(numel(nodes)-1, 2);
    for j = 2:numel(nodes)-1
        d = nodes(j);
        tg(j-1,:) = [layerX(layerN(d)) - HGap/2, y(d) + szN(d,2)/2 - yShift];
    end
    tg(end,:) = [cxb, D(2)];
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
    if sceneAware, scene = [scene; toSeg(Q,k)]; end %#ok<AGROW>
end
end

function routes = refineRows(routes, back, fwdIdx, chains, layerN, layer, layerX, HGap, ...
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
            Q = longRowPoly(S, D, r, layer(a), layer(b), layerX, HGap);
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

function P = longRowPoly(S, D, row, la, lb, layerX, HGap)
cx0 = layerX(la+1) - HGap/2;
cxb = layerX(lb) - HGap/2;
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


function [y,count] = polishRows(y, orderN, szN, gapN, deltaN, setsIn, esrc, n)
% Shift a real node inside its layer so one incoming edge becomes straight.
% Accepted only when the layer stays ordered with its minimum gaps and the sum
% of |dy| over that node's incoming edges strictly falls.
maxShift = 12;
count = 0;
for l = 1:numel(orderN)
    nodes = orderN{l};
    for i = 1:numel(nodes)
        v = nodes(i);
        if v > n, continue; end            % never move a dummy
        a = setsIn{v};
        if isempty(a), continue; end
        cur = sum(abs(y(v) - (y(esrc(a)) + deltaN(a))));
        if cur == 0, continue; end
        best = 0; bestGain = 0;
        for k = reshape(a,1,[])
            d = y(esrc(k)) + deltaN(k) - y(v);   % shift that nulls this edge
            if abs(d) < 0.5 || abs(d) > maxShift, continue; end
            ny = y(v) + d;
            if ~fitsLayer(ny, i, nodes, y, szN, gapN), continue; end
            nc = sum(abs(ny - (y(esrc(a)) + deltaN(a))));
            if cur - nc > bestGain
                bestGain = cur - nc; best = d;
            end
        end
        if best ~= 0
            y(v) = y(v) + best;
            count = count + 1;
        end
    end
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
function orderN = transposePass(orderN, outE, inE, esrc, edst, posN, layerN, L)
% 相邻交换：若交换后局部交叉严格下降则接受。每层最多扫两遍。
for l = 1:L
    nodes = orderN{l};
    if numel(nodes) < 2, continue; end
    for sweep = 1:2
        improved = false;
        for i = 1:numel(nodes)-1
            a = nodes(i); b = nodes(i+1);
            c0 = localCross(a,b,outE,inE,esrc,edst,posN,layerN);
            posN(a) = i+1; posN(b) = i;
            c1 = localCross(a,b,outE,inE,esrc,edst,posN,layerN);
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

function c = localCross(a,b,outE,inE,esrc,edst,posN,layerN)
% 只统计与 a、b 相连、且位于同一层对的边对之间的交叉。
c = 0;
ka = [outE{a}; inE{a}]; kb = [outE{b}; inE{b}];
for i = 1:numel(ka)
    e1 = ka(i); u1 = esrc(e1); v1 = edst(e1);
    for j = 1:numel(kb)
        e2 = kb(j); u2 = esrc(e2); v2 = edst(e2);
        if u1 == u2 || v1 == v2, continue; end
        if layerN(u1) ~= layerN(u2), continue; end
        if (posN(u1) - posN(u2)) * (posN(v1) - posN(v2)) < 0
            c = c + 1;
        end
    end
end
end

function c = countCrossingsExpanded(esrc, edst, posN, layerN)
% 展开图上所有边都相邻。层内位置每层独立编号，必须按源层分组后再数逆序，
% 否则不同层对的边会混排，得到错误的交叉数。
c = 0;
if isempty(esrc), return; end
srcLayer = layerN(esrc);
pairs = sortrows([srcLayer, posN(esrc), posN(edst)]);
bounds = [1; find(diff(pairs(:,1))) + 1; size(pairs,1) + 1];
for b = 1:numel(bounds)-1
    tgt = pairs(bounds(b):bounds(b+1)-1,3);
    if issorted(tgt), continue; end
    width = max(tgt); tree = zeros(width,1);
    for i = 1:numel(tgt)
        t = tgt(i); le = 0;
        while t > 0
            le = le + tree(t); t = bitand(t, t-1);
        end
        c = c + (i-1-le);
        t = tgt(i);
        while t <= width
            tree(t) = tree(t) + 1; t = bitor(t, t-1) + 1;
        end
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
