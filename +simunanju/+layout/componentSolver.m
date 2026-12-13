function [xy, info] = componentSolver(g, opt)
%COMPONENTSOLVER Lay out each connected group on its own, then pack the groups.
%   Real automotive layers are not one graph: they are several independent
%   boolean chains (one per function) that share the canvas. A global layered
%   solve interleaves those chains, which is where most crossings and the
%   squeezed columns come from. This solves each weakly connected component
%   with the same layered solver and channel routing, then stacks the groups
%   in their original top-to-bottom order.
%
%   [xy, info] = componentSolver(g, opt)
%   opt: HGap, VGap, OrderIterations, PortRows, BalanceLayers, RootNodes
%   info.routes is in GLOBAL edge order (applyRoutes/coveredRoots contract).
arguments
    g
    opt
end
n = numel(g.blocks);
xy = zeros(n,2);
info = struct('layers',0,'crossings',0,'routes',{cell(size(g.edges,1),1)}, ...
    'dummies',0,'requestedDummies',0,'deferredLongEdges',0);
if n == 0, return; end
[grp,nc] = components(g.edges,n);
sizes = accumarray(grp,1);
if nc <= 1 || all(sizes < 2)
    [xy,one] = solveOne(1:n,g,opt,[]);
    info.layers = one.layers; info.crossings = one.crossings;
    info.dummies=one.dummies; info.requestedDummies=one.requestedDummies;
    info.deferredLongEdges=one.deferredLongEdges;
    % A degenerate graph (no forward channels, e.g. top/bottom ports only) can
    % come back without routes. Keep the empty global-shaped cell rather than
    % letting one optional candidate abort the whole preview.
    if isfield(one,'routes'), info.routes = one.routes; end
    return
end
comps = cell(nc,1); bbox = zeros(nc,4); key = zeros(nc,1); compRows = cell(nc,1);
for c = 1:nc
    idx = find(grp == c); comps{c} = idx;
    p = double(get_param(g.blocks{idx(1)},'Position')); key(c) = p(2);
    if numel(idx) == 1
        xy(idx,:) = [0 0];
        bbox(c,:) = [0 0 g.sz(idx,1) g.sz(idx,2)];
        continue
    end
    map = zeros(n,1); map(idx) = (1:numel(idx))';
    rows = ismember(g.edges(:,1),idx) & ismember(g.edges(:,2),idx);
    compRows{c} = find(rows);
    e = [map(g.edges(rows,1)) map(g.edges(rows,2)) g.edges(rows,3) g.edges(rows,4)];
    lr = [];
    if ~isempty(opt.RootNodes)
        keep = opt.RootNodes(ismember(opt.RootNodes,idx));
        lr = map(keep);
    end
    [sub,li] = solveOne(idx,g,opt,lr,e);
    xy(idx,:) = sub;
    bbox(c,:) = [min(sub,[],1) max(sub + g.sz(idx,:),[],1)];
    info.layers = max(info.layers,li.layers); info.crossings = info.crossings + li.crossings;
    info.dummies=info.dummies+li.dummies;
    info.requestedDummies=info.requestedDummies+li.requestedDummies;
    info.deferredLongEdges=info.deferredLongEdges+li.deferredLongEdges;
    for j = 1:numel(compRows{c}), info.routes{compRows{c}(j)} = li.routes{j}; end
end
% Pack: original top-to-bottom order, one group under the next.
[~,ord] = sort(key);
yoff = 0;
for j = 1:numel(ord)
    c = ord(j); idx = comps{c};
    shift = [0 yoff] - bbox(c,1:2);
    xy(idx,:) = xy(idx,:) + shift;
    for r = reshape(compRows{c},1,[])
        if ~isempty(info.routes{r}), info.routes{r} = info.routes{r} + shift; end
    end
    yoff = yoff + (bbox(c,4)-bbox(c,2)) + 90;
end
end

function [sub, info] = solveOne(idx, g, opt, localRoots, localEdges)
if nargin < 5 || isempty(localEdges)
    e = g.edges;
    sub_n = numel(g.blocks);
else
    e = localEdges;
    sub_n = numel(idx);
end
if nargin >= 4 && ~isempty(localRoots)
    rootArg = unique(localRoots,'stable');
else
    rootArg = [];
end
[sub, info] = simunanju.layout.layeredLayout(sub_n, g.sz(idx,:), e, ...
    'HGap',opt.HGap,'VGap',opt.VGap,'NIn',g.nIn(idx),'NOut',g.nOut(idx), ...
    'InOffset',g.inOffset(idx),'OutOffset',g.outOffset(idx), ...
    'RootNodes',rootArg,'OrderIterations',opt.OrderIterations, ...
    'BalanceLayers',opt.BalanceLayers,'PortRows',opt.PortRows);
end

function [grp, nc] = components(edges, n)
parent = 1:n;
for k = 1:size(edges,1)
    a = edges(k,1); b = edges(k,2);
    ra = a; while parent(ra) ~= ra, ra = parent(ra); end
    rb = b; while parent(rb) ~= rb, rb = parent(rb); end
    if ra ~= rb, parent(rb) = ra; end
end
roots = zeros(n,1);
for k = 1:n
    r = k; while parent(r) ~= r, r = parent(r); end
    roots(k) = r;
end
[~,~,grp] = unique(roots);
nc = max(grp);
end
