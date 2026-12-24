function test_port_grid_rows()
%TEST_PORT_GRID_ROWS Pure solver checks for Simulink-grid row placement,
% separation and fan-out orientation. No Simulink model is required.

n = 6;
sz = [20 20; 20 30; 25 25; 20 20; 20 20; 20 20];
% Cycle 1 -> 3 -> 4 -> 5 -> 1 plus a two-branch fan-out 4 -> 5, 6.
edges = [1 3 1 1; 2 3 1 2; 3 4 1 1; 4 5 1 1; 4 6 1 1; 5 1 1 1];
inOffset = {10, zeros(0,1), [7;19], 10, 10, 10};
outOffset = {10, 15, 12, [5;15], 10, zeros(0,1)};
outPoint = {[20 10], [20 15], [25 12], [20 5;20 15], [20 10], zeros(0,2)};
inPoint = {[0 10], zeros(0,2), [0 7;0 19], [0 10], [0 10], [0 10]};
nIn = [1;0;2;1;1;1]; nOut = [1;1;1;2;1;0];
inSide = {1, zeros(0,1), [1;1], 1, 1, 1};
outSide = {2, 2, 2, [2;2], 2, zeros(0,1)};

[xy,info] = simunanju.layout.layeredLayout(n,sz,edges, ...
    'HGap',70,'VGap',40,'NIn',nIn,'NOut',nOut, ...
    'InOffset',inOffset,'OutOffset',outOffset, ...
    'InPoint',inPoint,'OutPoint',outPoint, ...
    'InSide',inSide,'OutSide',outSide,'RootNodes',[1;2], ...
    'BalanceLayers',true,'PortRows',true,'FanoutBalance',true, ...
    'NodeGap',13,'Stagger',true,'RowOrderSearch',true);

assert(isequal(size(xy),[n 2]) && all(isfinite(xy),'all'), ...
    'layeredLayout must return finite coordinates for every node.');
assert(info.globalRows.applied, ...
    'The global row solver should run on this budgeted cyclic graph.');
for a = 1:n
    for b = a+1:n
        overlapX = min(xy(a,1)+sz(a,1),xy(b,1)+sz(b,1)) - max(xy(a,1),xy(b,1));
        overlapY = min(xy(a,2)+sz(a,2),xy(b,2)+sz(b,2)) - max(xy(a,2),xy(b,2));
        assert(overlapX <= 0 || overlapY <= 0, ...
            'Global row placement must not overlap real blocks.');
    end
end

offs = info.gridOffsets(:);
realNodes = isfinite(offs);
assert(any(realNodes),'At least the real blocks must carry port-grid anchors.');
residual = mod(round(xy(realNodes,2)) + offs(realNodes),5);
assert(all(abs(residual-residual(1)) < 1e-6), ...
    'Every east/west port anchor must lie on the same 5 px Simulink grid.');

% Fan-out branches from node 4 to nodes 5 and 6 share output port 1.
srcRow = xy(4,2) + outOffset{4}(1);
tgtRow = [xy(5,2)+inOffset{5}(1); xy(6,2)+inOffset{6}(1)];
assert(all(tgtRow >= srcRow-0.51) || all(tgtRow <= srcRow+0.51), ...
    'A split source must be placed outside the target-row interval.');
end
