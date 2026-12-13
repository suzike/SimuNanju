function test_sift_order()
%TEST_SIFT_ORDER Pure graph regressions; run directly with the repo and tests on path.
checkNoMoves();
checkBothBoundaries();
checkLocalMinima();
checkRandomGraphs();
checkBudgets();
checkExpansion();
checkSharedPins();
checkTerminalBanks();
checkPinnedPermutations();
fprintf('test_sift_order: all assertions passed\n');
end

function checkNoMoves()
emptyEdges = zeros(0,2);
order = {zeros(0,1); [3 1 2]; zeros(1,0)};
assert(isequal(checked(order,emptyEdges,4,40),order));
assert(isequal(checked({1},emptyEdges,4,40),{1}));
order = {[2;1], [3 4]};
edges = [2 4; 1 3];   % one removable crossing, but no sweep permitted
assert(isequal(checked(order,edges,0,40),order));

% Both stars meet at vertex 3: shared sources/destinations never cross.
% The two long edges WOULD cross; neither they nor same-layer edges count.
order = {[2 1]; 3; [4;5]};
edges = [2 3; 3 1; 5 3; 3 4; 2 5; 4 1; 2 1; 4 5];
[out,c] = checked(order,edges,3,40);
assert(c == 0 && isequal(out,order),'Shared endpoints or nonadjacent edges broke a tie.');

% K2,2 costs one for EVERY order. A tie must not sort the input by ID.
order = {[2 1], [4;3]};
[out,c] = checked(order,[1 3; 2 4; 1 4; 2 3],3,40);
assert(c == 1 && isequal(out,order),'A positive-cost tie changed the input order.');
end

function checkBothBoundaries()
% Only the middle layer fits the cap. Reversing its first two vertices
% trades three crossings on one side for one on the other. Deduplicating
% the parallel edge would make it a tie; ignoring the heavy side misses it.
for k = [2 11]   % exercise both exact and insertion paths
    for heavySide = 1:2
        o = anchored(k); u = o{1}; m = o{2}; d = o{3};
        if heavySide == 1
            o = o.'; o{2} = m.';   % actually move a column vector in a column cell array
            heavy = [u(2) m(1); u(1) m(2)]; light = [m(1) d(1); m(2) d(2)];
        else
            heavy = [m(1) d(2); m(2) d(1)]; light = [u(1) m(1); u(2) m(2)];
        end
        e = [heavy; heavy(1,:); heavy(1,:); light];
        e([2 end],:) = e([2 end],[2 1]);   % opposite directions within each crossing pair
        assert(crossings(o,e) == 3);
        [out,c] = checked(o,e,1,k);
        assert(c == 1,'Ignoring boundary %d or edge multiplicity (width %d): got %d.',heavySide,k,c);
        assert(isequal(checked(out,e,1,k),out),'Did not keep an already optimal order.');
    end
end
end

function checkLocalMinima()
% A,B,C initially cost 3. BAC and ACB each cost 4, but CAB costs 2.
% Padding with isolates keeps that witness and forces the actual insertion
% path at widths 11 and 40; solving a three-vertex layer alone tests only DP.
for k = [3 11 40]
    o = anchored(k); u = o{1}; m = o{2}; d = o{3};
    a = m(1); b = m(2); c = m(3);
    e = [a d(2); a d(3); u(1) b; b d(3); u(2) c; u(3) c; c d(1)];
    assert(crossings(o,e) == 3);
    for j = 1:k-1
        q = o; q{2}([j j+1]) = m([j+1 j]);
        assert(crossings(q,e) >= 3,'Fixture permits an improving adjacent swap.');
    end
    q = o; q{2}(1:3) = [c a b]; assert(crossings(q,e) == 2);
    [out,cost] = checked(o,e,1,k);
    assert(cost == 2,'Width %d failed to escape the adjacent-swap minimum.',k);
    assert(isequal(checked(o,e,1,k),out),'Identical input gave a different optimum.');
end

% A harder four-vertex core: no single insertion improves 2, yet BDAC
% costs 1. The exact solver must escape even at its upper width of ten.
o = anchored(10); u = o{1}; m = o{2}; d = o{3};
e = [u(2) m(1); m(1) d(3); u(3) m(2); m(2) d(2); u(3) m(3); m(4) d(2); m(4) d(3)];
assert(crossings(o,e) == 2);
for from = 1:4
    rest = m(1:4); rest(from) = [];
    for to = 1:4
        q = o; q{2}(1:4) = [rest(1:to-1) m(from) rest(to:end)];
        assert(crossings(q,e) >= 2,'Fixture permits an improving single insertion.');
    end
end
q = o; q{2}(1:4) = m([2 4 1 3]); assert(crossings(q,e) == 1);
[~,cost] = checked(o,e,1,10);
assert(cost == 1,'Width-ten exact solver stopped at an insertion-local minimum.');
end

function checkRandomGraphs()
stream = RandStream('mt19937ar','Seed',47061);   % do not alter the caller's RNG
for trial = 1:24
    k = 2 + mod(trial,4);   % at most 5! candidate middle orders
    ids = randperm(stream,3*k+2);   % ranks and layers cannot be inferred from IDs
    u = ids(1:k+1); m = ids(k+2:2*k+1); d = ids(2*k+2:end);
    o = {u; m.'; d};
    pick = @(nodes) reshape(nodes(randi(stream,numel(nodes),2*k+1,1)),[],1);
    adjacent = [pick(u) pick(m); pick(m) pick(d)];
    e = [adjacent; adjacent(1,:); adjacent(end,:); u(1) d(end); m(1) m(end)];
    flip = rand(stream,size(e,1),1) < 0.5; e(flip,:) = e(flip,[2 1]);

    % A bounded layer solve is exact only conditional on fixed neighbours.
    p = perms(m); q = o; best = inf;
    for j = 1:size(p,1)
        q{2} = p(j,:); best = min(best,crossings(q,e));
    end
    [~,cost] = checked(o,e,1,k);
    assert(cost == best,'Seed 47061 trial %d: got %d; exhaustive minimum %d.',trial,cost,best);
    % With ALL layers mobile, require only non-worsening and exact accounting.
    checked(o,e,4,k+1);
end
end

function checkBudgets()
n = 41; o = {1:n, (2*n:-1:n+1).'}; e = [(1:n).' (n+1:2*n).'];
[out,c] = checked(o,e,2,40);
assert(isequal(out,o) && c == n*(n-1)/2,'An oversized but improvable layer moved.');

% 8400 distinct destinations. The wide layer is fixed; each inversion of
% its three source groups costs fan^2. Do not build an 8400-by-8400 oracle
% or impose a machine-specific timeout. A budget skip is an acceptable no-op.
fan = 2800; sinks = 4:3+3*fan; o = {[2;1;3],sinks};
e = [repelem((1:3).',fan) sinks.'];
[out,stats] = runSift(o,e,2,40);
coarse = [(1:3).' (4:6).'];
after = fan^2 * crossings({out{1},4:6},coarse);
assert(after <= fan^2 && stats.crossingsSaved == fan^2-after, ...
    'High-fanout budget worsened the input or misreported the saving.');
end

function checkExpansion()
% One hundred real blocks, but >2,000 additional ranks along bypass wires.
n=100; sz=repmat([40 30],n,1); chain=[(1:n-1).' (2:n).' ones(n-1,2)];
extra=[ones(25,1) (76:100).' (2:26).' 2*ones(25,1)];
edges=[chain;extra]; requested=sum(extra(:,2)-2);
[x,a]=simunanju.layout.layeredLayout(n,sz,edges);
assert(a.requestedDummies==requested && a.dummies<=2048 && a.deferredLongEdges>0);
assert(all(diff(x(:,1))>0) && numel(a.routes)==size(edges,1));
assert(nnz(cellfun(@isempty,a.routes))==a.deferredLongEdges);
[x2,b]=simunanju.layout.layeredLayout(n,sz,flipud(edges));
assert(isequal(x,x2) && isequal(a.routes,flipud(b.routes)),'Budget selection depends on edge order.');
% Unsorted duplicate, self loop, short leg sharing a deferred source port.
e=[3 4;2 2;1 2;1 4;2 3;3 4];
[~,q]=simunanju.layout.layeredLayout(4,sz(1:4,:),e,'MaxDummies',1);
% 2 -> 3 shares the self-loop's output; 1 -> 2 shares the deferred edge's.
assert(isequal(cellfun(@isempty,q.routes),logical([0;1;1;1;1;0])) && isequal(q.routes{1},q.routes{6}));
[~,p]=simunanju.layout.layeredLayout(4,sz(1:4,:),e,'MaxDummies',2);
assert(p.dummies==2 && p.deferredLongEdges==0 && isempty(p.routes{2}) && ~isempty(p.routes{4}));
% A short parallel component cannot move its producer past either sink.
[xy,~]=simunanju.layout.layeredLayout(7,sz(1:7,:),[1 2;1 3;4 5;5 6;6 7],'BalanceLayers',true);
assert(all(xy([2 3],1)>xy(1,1)));
end

function checkSharedPins()
% The same graph with a shared source, then a shared destination. The edge
% list deliberately disagrees with the incoming block order: its row index
% is NOT a physical pin rank. Only the shared block's height should matter.
emptyBank = zeros(0,2);
for reverse = [false true]
    if reverse
        o = {[3;2],1}; e = [2 1; 3 1]; field = 'dstY'; movable = 1;
    else
        o = {1,[3;2]}; e = [1 2; 1 3]; field = 'srcY'; movable = 2;
    end
    assert(isequal(checked(o,e,1,2),o),'Node-only crossing count split a shared endpoint.');
    pins = struct('srcY',[20;20],'dstY',[20;20],'inputs',emptyBank,'outputs',emptyBank);
    [out,s] = runSift(o,e,1,2,pins);
    assert(isequal(out,o) && s.crossingsSaved == 0,'Shared physical pin was split by edge order.');
    pins.(field) = [10;30];   % node 2 now connects above node 3
    [out,s] = runSift(o,e,1,2,pins);
    expected = o; expected{movable} = [2;3];
    assert(isequal(out,expected) && s.crossingsSaved == 1,'Different heights on one block were tied.');
end
end

function checkTerminalBanks()
% No internal segments and only one layer. The two banks agree on the
% order 2,1,3, but their ties carry different information. Each bank alone
% loses at least one constraint. Serials need not be dense or list-ordered.
o = {[3;1;2]}; e = zeros(0,2);
pins = struct('srcY',[],'dstY',[],'inputs',[1 7; 3 20; 2 7], ...
    'outputs',[3 9; 2 1; 1 9]);
[out,s] = runSift(o,e,1,3,pins);
assert(isequal(out,{[2;1;3]}) && s.crossingsSaved == 4,'Expected two inversions saved per bank.');

% Comparable serials exist only WITHIN a bank. Pooling these rows (or
% treating a tie as a reason to sort by vertex ID) would move vertex 1.
o = {[2;1]}; pins.inputs = [1 1]; pins.outputs = [2 50];
[out,s] = runSift(o,e,1,2,pins);
assert(isequal(out,o) && s.crossingsSaved == 0,'Compared unrelated input and output bank rows.');
end

function checkPinnedPermutations()
% Four movable nodes, two fixed neighbours (width 5 > cap 4). For each
% middle node record its peer row at the left block, right block, input
% bank and output bank. The four independent orderings deliberately clash.
o = anchored(4); o{2} = [9 6 7 8]; m = (6:9).';
rows = [1 3 4 2; 4 1 4 1; 3 1 2 3; 2 4 3 4];   % row i belongs to m(i)
left =  [ones(4,1) m rows(:,1) 12*ones(4,1)];
right = [m 10*ones(4,1) 13*ones(4,1) rows(:,2)];
clean = [left;right];   % [src dst srcY dstY]
inputs = [m rows(:,3)]; outputs = [m rows(:,4)];

% Enumerate all 4! orders; for each count strict inversions bank by bank.
% No production ranks or edge-normalisation routine is used by this oracle.
p = perms(m); costs = zeros(size(p,1),1);
for j = 1:size(p,1)
    r = rows(p(j,:)-5,:);
    for a = 1:3
        costs(j) = costs(j) + nnz(r(a,:) > r(a+1:end,:));
    end
end
before = costs(ismember(p,o{2},'rows')); best = min(costs);
assert(before == 14 && best == 8 && nnz(costs==best) == 1,'Invalid enumeration fixture.');

% Same graph again: reverse selected segments WITH their physical pin rows,
% interleave both cuts and mix in attractive but irrelevant same/long edges.
mixed = clean; rev = [1 4 6 8]; mixed(rev,:) = mixed(rev,[2 1 4 3]);
noise = [9 6 80 2; 1 10 55 3; 11 2 2 80];
mixed = [noise(1,:); mixed([8 2 6],:); noise(2,:); mixed([1 7 5],:); noise(3,:); mixed([4 3],:)];
for segments = {clean,mixed}
    seg = segments{1}; pins = struct('srcY',seg(:,3),'dstY',seg(:,4),'inputs',inputs,'outputs',outputs);
    [out,s] = runSift(o,seg(:,1:2),1,4,pins);
    assert(isequal(out{2},p(costs==best,:)) && s.crossingsSaved == before-best, ...
        'The pinned order or saving disagrees with exhaustive enumeration.');
end
end

function order = anchored(k)
% The k+1 wide neighbours cannot move under a maxLayer cap of k.
order = {1:k+1, k+2:2*k+1, (2*k+2:3*k+2).'};
end

function [out,c] = checked(order,edges,sweeps,cap)
[out,stats] = runSift(order,edges,sweeps,cap);
before = crossings(order,edges); c = crossings(out,edges);
assert(c <= before,'True crossing count increased: %d -> %d.',before,c);
assert(stats.crossingsSaved == before-c,'Reported saving %d; independently counted %d -> %d.', ...
    stats.crossingsSaved,before,c);
end

function [out,stats] = runSift(order,e,sweeps,cap,varargin)
L = numel(order); layerN = zeros(sum(cellfun(@numel,order)),1);
for l = 1:L, layerN(order{l}) = l; end
[out,stats] = simunanju.layout.siftOrder(order,e(:,1),e(:,2),layerN,L,sweeps,cap,varargin{:});
assert(iscell(out) && isequal(size(out),size(order)),'Changed the shape of the order cell array.');
for l = 1:L
    assert(isequal(size(out{l}),size(order{l})) && isequal(sort(out{l}),sort(order{l})), ...
        'Layer %d lost its vector shape or vertex permutation.',l);
    if numel(order{l}) > cap
        assert(isequal(out{l},order{l}),'Layer %d exceeds the width budget but moved.',l);
    end
end
end

function count = crossings(order,edges)
% Independent geometric oracle: for each actual cut, find both endpoint
% heights by membership. Two segments cross iff their strict order reverses.
% Visit each unordered pair of edge ROWS once (parallel edges keep weight).
count = 0;
for l = 1:numel(order)-1
    [inU,u] = ismember(edges,order{l}); [inD,d] = ismember(edges,order{l+1});
    onCut = any(inU,2) & any(inD,2);
    u = sum(u(onCut,:),2); d = sum(d(onCut,:),2);
    for j = 2:numel(u)
        count = count + nnz((u(j)-u(1:j-1)).*(d(j)-d(1:j-1)) < 0);
    end
end
end
