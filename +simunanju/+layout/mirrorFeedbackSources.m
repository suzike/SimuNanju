function [count,restore] = mirrorFeedbackSources(scope)
%MIRRORFEEDBACKSOURCES Mirror the compact source block of each feedback SCC.
% A cycle-closing buffer is often cheapest to draw when its output faces the
% upstream block. Only right-facing non-protected blocks are candidates; the
% returned closure restores every changed orientation for rollback or tests.

arguments
    scope
end
g = simunanju.layout.buildGraph(scope);
n = numel(g.blocks);
changed = strings(0,1);
if n < 2 || isempty(g.edges)
    count = 0;
    restore = @() [];
    return
end
adj = cell(n,1);
rev = cell(n,1);
outdeg = zeros(n,1);
for e = 1:size(g.edges,1)
    u = g.edges(e,1);
    v = g.edges(e,2);
    if u == v || u < 1 || v < 1 || u > n || v > n
        continue
    end
    adj{u}(end+1,1) = v; %#ok<AGROW>
    rev{v}(end+1,1) = u; %#ok<AGROW>
    outdeg(u) = outdeg(u) + 1;
end
seen = false(n,1);
order = zeros(0,1);
for root = 1:n
    if ~seen(root), dfsOrder(root); end
end
comp = zeros(n,1);
nc = 0;
for i = numel(order):-1:1
    v = order(i);
    if comp(v) > 0, continue; end
    nc = nc + 1;
    dfsComp(v,nc);
end
for c = 1:nc
    members = find(comp == c);
    if numel(members) < 2
        continue
    end
    % Prefer the cycle's compact buffer leaf (fewest outgoing edges), then
    % the smallest rectangle so the mirror cannot churn a branching hub.
    score = [outdeg(members), g.sz(members,1) .* g.sz(members,2), members];
    [~,ix] = sortrows(score);
    for m = members(ix(1))
        b = g.blocks{m};
        try
            if ~strcmp(get_param(b,'Orientation'),'right'), continue; end
            if any(strcmp(get_param(b,'BlockType'),{'Inport','Outport'}))
                continue
            end
            set_param(b,'Orientation','left');
            changed(end+1,1) = string(b); %#ok<AGROW>
        catch
        end
    end
end
count = numel(changed);
restore = @() restoreAll(changed);

    function dfsOrder(v)
        seen(v) = true;
        for w = reshape(adj{v},1,[])
            if ~seen(w), dfsOrder(w); end
        end
        order(end+1,1) = v; %#ok<AGROW>
    end
    function dfsComp(v,c)
        comp(v) = c;
        for w = reshape(rev{v},1,[])
            if comp(w) == 0, dfsComp(w,c); end
        end
    end
end

function restoreAll(blocks)
for k = 1:numel(blocks)
    b = char(blocks(k));
    if getSimulinkBlockHandle(b) > 0
        try
            set_param(b,'Orientation','right');
        catch
        end
    end
end
end
