function roots = coveredRoots(scope, G, info)
%COVEREDROOTS Line trees the channel router will rewrite completely.
%   rerouteAll can skip these: applyRoutes writes every handle in the tree a
%   moment later, so letting Simulink route them first is wasted work. Routing
%   is the dominant per-candidate cost, not the file copy or the metrics.
%   A tree is listed only when EVERY leaf of the tree has a route; a partially
%   covered tree must still go through the auto-router or its uncovered branch
%   keeps the pre-move geometry.
roots = zeros(0,1);
if ~isfield(info,'routes') || isempty(info.routes) || isempty(G.edges), return; end
m = size(G.edges,1);
leafH = zeros(0,1);
for k = 1:m
    if isempty(info.routes{k}), continue; end
    b = G.edges(k,2); iv = G.edges(k,4);
    ph = get_param(G.blocks{b},'PortHandles');
    if iv > numel(ph.Inport) || ph.Inport(iv) == -1, continue; end
    L = get_param(ph.Inport(iv),'Line');
    if isempty(L) || L <= 0, continue; end
    leafH(end+1,1) = L; %#ok<AGROW>
end
if isempty(leafH), return; end
leafH = unique(leafH);

allLines = find_system(scope,'SearchDepth',1,'FindAll','on','LookUnderMasks','all', ...
    'FollowLinks','off','Type','line');
allLines = allLines(:);
if isempty(allLines), return; end
parent = -ones(numel(allLines),1);
rootOf = allLines;
for i = 1:numel(allLines)
    h = allLines(i);
    while true
        p = get_param(h,'LineParent');
        if isempty(p) || p == -1, break; end
        h = p;
    end
    rootOf(i) = h;
    p = get_param(allLines(i),'LineParent');
    if isempty(p), p = -1; end
    parent(i) = p;
end
for r = reshape(unique(rootOf),1,[])
    members = allLines(rootOf == r);
    [~,mi] = ismember(members, allLines);
    inner = ismember(members, parent(mi));   % indexed by members, not all lines
    leaves = members(~inner);
    if all(ismember(leaves, leafH))
        roots(end+1,1) = r; %#ok<AGROW>
    end
end
end
