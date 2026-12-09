function rerouteAll(scope)
%REROUTEALL Re-route every line in one layer after blocks have moved.
%   Simulink.BlockDiagram.routeLine(roots) only re-routes the root of each
%   line tree; branch children keep the points they had before the blocks
%   moved, so they end up inside blocks. Routing the roots first and then
%   every line handle makes the whole tree follow the new geometry.
%   Verified on slrgex_slexLawOfLargeNumbersExample: through-block 10 -> 0.
%
%   Read/write on the caller's disposable copy only; no topology change.

ls = find_system(scope, 'SearchDepth', 1, 'FindAll', 'on', ...
    'LookUnderMasks', 'all', 'FollowLinks', 'off', 'Type', 'line');
if isempty(ls), return; end
ls = ls(:);
parents = arrayfun(@(l) get_param(l,'LineParent'), ls);
roots = ls(parents == -1);
if ~isempty(roots), Simulink.BlockDiagram.routeLine(roots); end
Simulink.BlockDiagram.routeLine(ls);
end
