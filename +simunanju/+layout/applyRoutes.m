function report = applyRoutes(scope, G, info)
%APPLYROUTES Write channel-routed orthogonal polylines into the existing line trees.
%   Simulink's auto-router turned an ordering with 1 crossing into 60 routed
%   crossings on slrgex_sf_climate_control. The layered solver already knows a
%   clear channel between every pair of columns and a reserved horizontal slot
%   for every long edge (dummy node); this pass writes those polylines directly.
%   Only Points change. Connectivity, names and line parameters are untouched.
%
%   Simulink line tree: a root's Points end at the BRANCH POINT, not at a
%   destination port; its DstPortHandle lists every port in the net. Children
%   start at the parent's last point. So each handle gets the shared trunk of
%   the routes in its subtree, extended along the exit channel to span every
%   child branch, and each child gets the suffix of its own route.

report = struct('nets',0,'routed',0,'skipped',0,'rollbackRoots',zeros(0,1));
if ~isfield(info,'routes'), return; end
m = size(G.edges,1);
if m == 0, return; end

leaf = zeros(m,1);
for k = 1:m
    if isempty(info.routes{k}), continue; end
    a = G.edges(k,1); ju = G.edges(k,3);
    b = G.edges(k,2); iv = G.edges(k,4);
    pha = get_param(G.blocks{a},'PortHandles');
    phb = get_param(G.blocks{b},'PortHandles');
    if ju > numel(pha.Outport) || pha.Outport(ju) == -1, continue; end
    if iv > numel(phb.Inport) || phb.Inport(iv) == -1, continue; end
    L = get_param(phb.Inport(iv),'Line');
    if isempty(L) || L <= 0, continue; end
    leaf(k) = L;
    % Snap both ends to the REAL port positions: Simulink draws ports outside
    % the block rectangle, and a route ending on the block edge makes it append
    % a diagonal connector. Block placement is rounded but port offsets are
    % not, so the true port y can differ by 1px from the solver's y; align the
    % adjacent waypoint too, otherwise the snap itself creates a diagonal.
    Q = info.routes{k};
    sp = get_param(pha.Outport(ju),'Position');
    dp = get_param(phb.Inport(iv),'Position');
    Q(1,:) = sp;
    Q(end,:) = dp;
    if size(Q,1) >= 3
        Q(2,2) = sp(2);
        Q(end-1,2) = dp(2);
    elseif size(Q,1) == 2 && abs(sp(2)-dp(2)) > 1e-9
        % straight run whose ports disagree: jog through the exit channel
        cx = round((sp(1)+dp(1))/2);
        Q = [sp; cx, sp(2); cx, dp(2); dp];
    end
    info.routes{k} = Q;
end

rootOf = zeros(m,1);
for k = 1:m
    if leaf(k) <= 0, continue; end
    h = leaf(k);
    while true
        p = get_param(h,'LineParent');
        if isempty(p) || p == -1, break; end
        h = p;
    end
    rootOf(k) = h;
end
roots = unique(rootOf(rootOf > 0));
allB = find_system(scope,'SearchDepth',1,'FindAll','on','LookUnderMasks','all', ...
    'FollowLinks','on','Type','block');
allB = allB(:); allB(allB == get_param(scope,'Handle')) = [];
BP = [];
if ~isempty(allB)
    P = get_param(allB,'Position');
    if iscell(P), BP = cell2mat(P); else, BP = reshape(double(P),1,4); end
end
for r = 1:numel(roots)
    h = roots(r);
    ks = find(rootOf == h);
    ks = ks(~cellfun(@isempty, info.routes(ks)));
    if isempty(ks), continue; end
    report.nets = report.nets + 1;
    snap = snapshot(h);
    try
        simunanju.layout.assignTree(h, ks, info.routes(ks), leaf(ks));
        % Absolute check, not a comparison against the auto-router: the caller
        % may have skipped routing this tree, so "before" would be the pre-move
        % geometry and the comparison meaningless. A route that hits a block or
        % leaves a diagonal is rolled back and the caller re-routes the tree.
        if simunanju.layout.treeDefects(h, BP) > 0
            restore(snap);
            report.rollbackRoots(end+1,1) = h;
            report.skipped = report.skipped + 1;
        else
            report.routed = report.routed + 1;
        end
    catch
        restore(snap);
        report.rollbackRoots(end+1,1) = h;
        report.skipped = report.skipped + 1;
    end
end
end

function snap = snapshot(root)
snap = struct('h',{},'pts',{});
stack = root;
while ~isempty(stack)
    h = stack(1); stack(1) = [];
    snap(end+1) = struct('h',h,'pts',get_param(h,'Points')); %#ok<AGROW>
    ch = get_param(h,'LineChildren'); ch = ch(ch > 0);
    stack = [stack; ch(:)]; %#ok<AGROW>
end
end

function restore(snap)
for k = 1:numel(snap)
    if ishandle(snap(k).h), set_param(snap(k).h,'Points',snap(k).pts); end
end
end
