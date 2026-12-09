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
%   info.crossings 统计相邻层前向边的块序交叉，不是最终布线交叉数。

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
if (~isempty(roots) && ~isvector(roots)) || any(roots(:) > n) || any(edges(:,1:2) > n, 'all')
    error('simunanju:layout:NodeIndex', 'Edge endpoints and RootNodes must index 1:n.');
end

% 保留物理方向与两端端口；自环不约束层次，但端口编号仍须合法。
e = unique(edges, 'rows');
outY = edgeOffsets(sz(:,2), e(:,1), e(:,3), opts.NOut, opts.OutOffset, 'Out');
[inY, nin] = edgeOffsets(sz(:,2), e(:,2), e(:,4), opts.NIn, opts.InOffset, 'In');
keep = e(:,1) ~= e(:,2);
src = e(keep,1); dst = e(keep,2); inPort = e(keep,4);
outY = outY(keep); inY = inY(keep);
m = numel(src);
xy = zeros(n,2);
info = struct('layers', 0, 'reversedEdges', 0, 'crossings', 0);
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
info.layers = L;

% ---------------- 3. 层内排序 ----------------
order = groupRows(layer, (1:n)', L);
crowded = find(cellfun(@numel, order) > 1);
posIn = ones(n,1);
for l = crowded'
    posIn(order{l}) = 1:numel(order{l});
end
delta = outY - inY;  % 对齐时 y(dst) = y(src) + delta
bias = delta / (2 * max(1, max(sz(:,2)) + opts.VGap));
for it = 1:opts.OrderIterations
    if isempty(crowded), break; end
    if mod(it,2) == 1
        sweep = crowded(crowded > 1); incident = fwdIn; peer = src; shift = bias;
    else
        sweep = flipud(crowded(crowded < L)); incident = fwdOut; peer = dst; shift = -bias;
    end
    for l = sweep'
        order{l} = resortByBarycenter(order{l}, incident, peer, shift, posIn);
        posIn(order{l}) = 1:numel(order{l});
    end
end

% ---------------- 4a. x 坐标 ----------------
maxW = accumarray(layer, sz(:,1), [L 1], @max);
layerX = cumsum([0; maxW(1:end-1,1) + opts.HGap]);

% ---------------- 4b. y 坐标：初始堆叠 ----------------
spacing = zeros(n,1);
for l = crowded'
    nodes = order{l};
    spacing(nodes) = cumsum([0; sz(nodes(1:end-1),2) + opts.VGap]);
end
y = spacing;

% ---------------- 4c. y 坐标：端口对齐的保序回归 ----------------
% 首遍只从上游传播：可行的单链无需迭代就能拉直。后续交替扫描，
% 收集每个实际分支和回边的两端约束；单节点层也可自由上下移动。
for pass = 1:opts.SmoothPasses
    if m == 0, break; end
    before = y;
    if mod(pass,2) == 1, sweep = 1:L; else, sweep = L:-1:1; end
    for l = sweep
        nodes = order{l};
        des = y(nodes);
        for i = 1:numel(nodes)
            v = nodes(i);
            if pass == 1
                a = fwdIn{v};
                cand = y(src(a)) + delta(a);
            else
                a = inE{v}; b = outE{v};
                cand = [y(src(a)) + delta(a); y(dst(b)) - delta(b)];
            end
            if isscalar(cand)
                des(i) = cand;
            elseif ~isempty(cand)
                des(i) = median(cand);
            end
        end
        if isscalar(nodes)
            y(nodes) = des;
        else
            off = spacing(nodes);
            y(nodes) = pava(des - off) + off;
        end
    end
    if all(abs(y(dst) - y(src) - delta) < 1e-9) || (pass > 1 && isequal(y, before))
        break
    end
end

xy = [layerX(layer), y - min(y)];
if nargout > 1
    info.crossings = countCrossings(layer, src(~back), dst(~back), posIn);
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

function ord = resortByBarycenter(ord, incident, peer, shift, posIn)
bc = posIn(ord);
for i = 1:numel(ord)
    k = incident{ord(i)};
    if ~isempty(k), bc(i) = mean(posIn(peer(k)) + shift(k)); end
end
[~, ix] = sort(bc);  % 稳定排序：相同重心保留上一轮顺序
ord = ord(ix);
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

% ======================================================================
function c = countCrossings(layer, src, dst, posIn)
% 相邻两层间的严格逆序对。同源按目标升序，同源或同目标都不算交叉。
c = 0;
adjacent = layer(dst) == layer(src) + 1;
src = src(adjacent); dst = dst(adjacent);
if ~any(posIn(src) > 1) || ~any(posIn(dst) > 1), return; end
pairs = sortrows([layer(src), posIn(src), posIn(dst)]);
bounds = [1; find(diff(pairs(:,1))) + 1; size(pairs,1) + 1];
for l = 1:numel(bounds)-1
    target = pairs(bounds(l):bounds(l+1)-1,3);
    if issorted(target), continue; end
    % 前缀计数树：每条边 O(log 层宽)，不两两枚举。
    width = max(target); tree = zeros(width,1);
    for i = 1:numel(target)
        t = target(i); le = 0;
        while t > 0
            le = le + tree(t); t = bitand(t, t-1);
        end
        c = c + (i-1-le);
        t = target(i);
        while t <= width
            tree(t) = tree(t) + 1; t = bitor(t, t-1) + 1;
        end
    end
end
end
