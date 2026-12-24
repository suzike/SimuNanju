function [x, stats] = compactColumns(n, sz, src, dst, layer, y, opts)
%COMPACTCOLUMNS Assign deterministic, collision-free left coordinates.
%
%   [x, stats] = simunanju.layout.compactColumns(n, sz, src, dst, layer, y, opts)
%
%   Layers remain the primary left-to-right ordering. Within that order,
%   nodes are pulled toward their successors while every forward edge keeps
%   EdgeGap pixels and vertically overlapping blocks keep BlockGap pixels.
%   The result is compact like a port-aware graph layout rather than a rigid
%   one-x-per-layer grid. Isolated blocks are packed separately so they cannot
%   stretch the drawing or sit on top of a connected component.

arguments
    n (1,1) double {mustBeInteger,mustBeNonnegative} = 0
    sz (:,2) double {mustBeReal,mustBeFinite,mustBeNonnegative} = zeros(0,2)
    src (:,1) double {mustBeInteger,mustBePositive} = zeros(0,1)
    dst (:,1) double {mustBeInteger,mustBePositive} = zeros(0,1)
    layer (:,1) double {mustBeInteger,mustBePositive} = zeros(0,1)
    y (:,1) double {mustBeReal,mustBeFinite} = zeros(0,1)
    opts.EdgeGap (1,1) double {mustBeReal,mustBeFinite,mustBeNonnegative} = 70
    opts.BlockGap (1,1) double {mustBeReal,mustBeFinite,mustBeNonnegative} = 40
    opts.VerticalTolerance (1,1) double {mustBeReal,mustBeFinite,mustBeNonnegative} = 2
end

if n == 0
    x = zeros(0,1);
    stats = struct('width',0,'edgeGap',opts.EdgeGap,'blockGap',opts.BlockGap, ...
        'isolated',0,'constraints',0);
    return;
end
if ~isequal(size(sz),[n 2]) || numel(layer) ~= n || numel(y) ~= n
    error('simunanju:compactColumns:Size','sz, layer and y must have one row per node.');
end
if numel(src) ~= numel(dst)
    error('simunanju:compactColumns:Edges','src and dst must have equal length.');
end
if any(src > n) || any(dst > n)
    error('simunanju:compactColumns:Index','Edge endpoint outside 1:n.');
end

L = max(layer);
adj = cell(n,1);
incoming = false(n,1);
edgeOut = false(n,1);
for k = 1:numel(src)
    u = src(k); v = dst(k);
    if u == v || layer(v) <= layer(u), continue; end
    adj{u}(end+1,1) = v; %#ok<AGROW>
    adj{u}(end+1,1) = sz(u,1) + opts.EdgeGap; %#ok<AGROW>
    incoming(v) = true;
    edgeOut(u) = true;
end
connected = incoming | ~cellfun(@isempty,adj);

% Blocks in later layers whose rectangles overlap vertically cannot share x.
% The layer order gives a deterministic, acyclic direction for these constraints.
for u = 1:n
    topU = y(u);
    botU = y(u) + sz(u,2);
    for v = 1:n
        if layer(v) <= layer(u), continue; end
        if ~connected(u) || ~connected(v), continue; end
        topV = y(v);
        botV = y(v) + sz(v,2);
        overlap = min(botU,botV) - max(topU,topV);
        if overlap > 0
            adj{u}(end+1,1) = v; %#ok<AGROW>
            gap = opts.BlockGap;
            if overlap <= opts.VerticalTolerance
                gap = min(gap,1);
            end
            adj{u}(end+1,1) = sz(u,1) + gap; %#ok<AGROW>
        end
    end
end

% Earliest feasible position: exact longest path because all constraints go
% from a lower layer to a higher layer.
x = zeros(n,1);
for l = 1:L
    nodes = find(layer == l & connected);
    for u = reshape(nodes,1,[])
        a = adj{u};
        for k = 1:2:numel(a)
            v = a(k); need = a(k+1);
            x(v) = max(x(v),x(u)+need);
        end
    end
end
width = max([0; x(connected)+sz(connected,1)]);

% Latest feasible position anchored to the same right boundary. This pulls
% sources and short branches toward their consumers. Sinks stay at their
% earliest feasible position instead of being pulled to the global right
% edge: a short readout (Scope) must remain beside its producer even when a
% different chain extends the diagram much farther right.
earliest = x;
late = zeros(n,1);
for l = L:-1:1
    nodes = find(layer == l & connected);
    for u = reshape(nodes,1,[])
        a = adj{u};
        if ~edgeOut(u)
            % A graph sink is a readout/terminal, not a chain continuation.
            % Keep it next to its producer even if it also has a pure
            % non-overlap relation to a farther trigger block.
            late(u) = earliest(u);
        else
            best = inf;
            for k = 1:2:numel(a)
                best = min(best,late(a(k))-a(k+1));
            end
            late(u) = best;
        end
    end
end
if any(connected)
    late(connected) = late(connected) - min(late(connected));
    x = late;
else
    x = zeros(n,1);
end
width = max([0; x(connected)+sz(connected,1)]);

% Unconnected blocks (documentation, dashboard shells, notes) are packed into
% free space at the left of connected content, never allowed to dominate the
% layout width. Prefer the same layer's left edge, then fall back to the right.
isolated = find(~connected);
placed = false(n,1);
placed(connected) = true;
for u = reshape(isolated,1,[])
    nodes = find(connected & layer == layer(u));
    candidates = [0; x(nodes)+sz(nodes,1)+opts.BlockGap; width+opts.EdgeGap];
    candidates = unique(candidates,'stable');
    for c = reshape(candidates,1,[])
        rect = [c, y(u), c+sz(u,1), y(u)+sz(u,2)];
        hit = false;
        for v = find(placed).'
            other = [x(v), y(v), x(v)+sz(v,1), y(v)+sz(v,2)];
            if rectOverlap(rect,other)
                hit = true;
                break;
            end
        end
        if ~hit
            x(u) = c;
            placed(u) = true;
            break;
        end
    end
    if ~placed(u)
        x(u) = max([0; x(placed)+sz(placed,1)]) + opts.EdgeGap;
        placed(u) = true;
    end
end
width = max([0; x+sz(:,1)]);
stats = struct('width',width,'edgeGap',opts.EdgeGap,'blockGap',opts.BlockGap, ...
    'isolated',numel(isolated),'constraints',sum(cellfun(@numel,adj))/2);
end

function tf = rectOverlap(a,b)
tf = min(a(3),b(3)) > max(a(1),b(1)) && ...
     min(a(4),b(4)) > max(a(2),b(2));
end
