function rerouteAll(scope, skipRoots)
%REROUTEALL Re-route line trees in one layer after blocks have moved.
%   Simulink.BlockDiagram.routeLine(roots) only re-routes the root of each line
%   tree; branch children keep the points they had before the blocks moved, so
%   they end up inside blocks. Routing the roots first and then every line
%   handle makes the whole tree follow the new geometry.
%   Verified on slrgex_slexLawOfLargeNumbersExample: through-block 10 -> 0.
%
%   rerouteAll(scope, skipRoots) leaves those root handles alone. The channel
%   router writes those trees itself, and routing is the dominant per-candidate
%   cost, so routing them here would be wasted work.
%
%   Read/write on the caller's disposable copy only; no topology change.

if nargin < 2, skipRoots = zeros(0,1); end
ls = find_system(scope, 'SearchDepth', 1, 'FindAll', 'on', ...
    'LookUnderMasks', 'all', 'FollowLinks', 'off', 'Type', 'line');
if isempty(ls), return; end
ls = ls(:);
skip = double(skipRoots(:));
parents = arrayfun(@(l) get_param(l,'LineParent'), ls);
roots = ls(parents == -1);
if ~isempty(skip)
    roots = roots(~ismember(roots, skip));
end
if ~isempty(roots), Simulink.BlockDiagram.routeLine(roots); end
if isempty(skip)
    Simulink.BlockDiagram.routeLine(ls);
    return
end
% Children of a skipped tree are skipped with it.
rootOf = ls;
for i = 1:numel(ls)
    h = ls(i);
    while true
        p = get_param(h,'LineParent');
        if isempty(p) || p == -1, break; end
        h = p;
    end
    rootOf(i) = h;
end
rest = ls(~ismember(rootOf, skip));
if ~isempty(rest), Simulink.BlockDiagram.routeLine(rest); end
end
