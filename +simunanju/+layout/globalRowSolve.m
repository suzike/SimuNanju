function [y, info] = globalRowSolve(y0, orderN, szN, gapN, esrc, edst, ...
    eSrcOff, eDstOff, chains, fanoutBalance, gridOffsets)
%GLOBALROWSOLVE Joint row placement for the expanded layered graph.
%
%   This is the native counterpart of a bend-minimising node placer:
%   top coordinates, bend indicators and port-row deviations are solved
%   together, with layer order/gap constraints and the MoRe rule that a long
%   edge may bend at most once along its dummy chain. The MILP backend is
%   optional; when it is unavailable or fails, y0 is returned unchanged.

arguments
    y0 (:,1) double {mustBeReal,mustBeFinite}
    orderN cell
    szN (:,2) double {mustBeReal,mustBeFinite,mustBeNonnegative}
    gapN (:,1) double {mustBeReal,mustBeFinite,mustBeNonnegative}
    esrc (:,1) double {mustBeInteger,mustBePositive}
    edst (:,1) double {mustBeInteger,mustBePositive}
    eSrcOff (:,1) double {mustBeReal,mustBeFinite}
    eDstOff (:,1) double {mustBeReal,mustBeFinite}
    chains cell
    fanoutBalance (1,1) logical = false
    gridOffsets (:,1) double = []
end

info = struct('applied',false,'reason','','bendsBefore',0,'bendsAfter',0, ...
    'elapsed',0,'toolbox',which('intlinprog'));
N = size(szN,1);
M = numel(esrc);
if N == 0 || M == 0 || numel(y0) ~= N || isempty(info.toolbox)
    info.reason = 'empty or solver unavailable';
    y = y0;
    return;
end
if N > 80 || M > 160
    info.reason = 'outside exact-solver budget';
    y = y0;
    return;
end
t0 = tic;
delta = eSrcOff(:) - eDstOff(:);
info.bendsBefore = nnz(abs((y0(edst)-y0(esrc)) - delta) > 0.5);

% Locate original fan-out branches.  A source port that feeds several
% destinations is a split hyperedge: placing those destinations on both sides
% of the source forces one side to turn back immediately and also makes a
% shared rectilinear trunk impossible.  Keep the branch group in the model so
% one orientation is chosen for all of its targets.
edgeId = zeros(N,N);
for e = 1:M
    edgeId(esrc(e),edst(e)) = e;
end
origCount = numel(chains);
origSrc = zeros(origCount,1);
origDst = zeros(origCount,1);
origStart = zeros(origCount,1);
origEnd = zeros(origCount,1);
origOut = zeros(origCount,1);
origIn = zeros(origCount,1);
for k = 1:origCount
    nodes = chains{k};
    if numel(nodes) < 2, continue; end
    a = nodes(1); b = nodes(end);
    e1 = edgeId(a,nodes(2));
    e2 = edgeId(nodes(end-1),b);
    if e1 <= 0 || e2 <= 0, continue; end
    origSrc(k) = a; origDst(k) = b;
    origStart(k) = e1; origEnd(k) = e2;
    origOut(k) = eSrcOff(e1);
    origIn(k) = eDstOff(e2);
end
validOrig = origStart > 0;
groups = cell(0,1);
groupKeys = zeros(0,2);
for k = find(validOrig).'
    key = [origSrc(k), round(origOut(k)*1000)];
    if isempty(groupKeys)
        g = [];
    else
        g = find(all(groupKeys == key,2),1);
    end
    if isempty(g)
        groups{end+1,1} = k; %#ok<AGROW>
        groupKeys(end+1,:) = key; %#ok<AGROW>
    else
        ids = groups{g};
        ids(end+1,1) = k;
        groups{g} = ids;
    end
end
fanGroups = find(cellfun(@numel,groups) >= 2);
if ~fanoutBalance
    fanGroups = zeros(0,1);
end
fanOrig = zeros(0,1);
fanGroup = zeros(0,1);
for g = reshape(fanGroups,1,[])
    ids = groups{g};
    fanOrig = [fanOrig; ids]; %#ok<AGROW>
    fanGroup = [fanGroup; repmat(g,numel(ids),1)]; %#ok<AGROW>
end
G = numel(fanGroups);
Kfan = numel(fanOrig);
if isempty(gridOffsets)
    gridIdx = zeros(0,1);
    gridOff = zeros(0,1);
else
    if numel(gridOffsets) ~= N
        error('simunanju:layout:GridOffsets','gridOffsets must match node count.');
    end
    gridIdx = find((1:N)' <= N & isfinite(gridOffsets(:)));
    gridOff = gridOffsets(gridIdx);
end
Ngrid = numel(gridIdx);

% Variables: node tops, one binary bend per expanded edge, then positive
% and negative signed port-row deviation for each edge, one fan-out
% orientation binary per split group, and one violation per split branch.
iy = (1:N)';
iz = N + (1:M)';
ip = N + M + (1:M)';
im = N + 2*M + (1:M)';
ig = N + 3*M + (1:G)';
iv = N + 3*M + G + (1:Kfan)';
iGrid = N + 3*M + G + Kfan + (1:Ngrid)';
T = N + 3*M + G + Kfan + Ngrid;

topWeight = 1;
bendWeight = 1e6;
lengthWeight = 100;
f = zeros(T,1);
f(iy) = topWeight;
deg = accumarray(esrc,1,[N 1]) + accumarray(edst,1,[N 1]);
isEndEdge = deg(esrc) == 1 | deg(edst) == 1;
f(iz) = bendWeight * (1 + 9*isEndEdge);
f(ip) = lengthWeight;
f(im) = lengthWeight;
splitWeight = 5e5 * double(fanoutBalance);
f(iv) = splitWeight;

Hmax = max(2000, sum(szN(:,2)) + sum(gapN) + sum(abs(delta)) + 1000);
Mbig = Hmax + max(abs(delta)) + 200;
tol = 0.5;

A = sparse([],[],[],0,T);
b = zeros(0,1);
eqA = sparse([],[],[],0,T);
eqb = zeros(0,1);

% Intra-layer order and minimum separation.
rows = {}; cols = {}; vals = {};
for l = 1:numel(orderN)
    nodes = orderN{l}(:);
    for k = 1:numel(nodes)-1
        a = nodes(k); c = nodes(k+1);
        need = szN(a,2) + gapN(a);
        rows{end+1} = [numel(b)+1, numel(b)+1]; %#ok<AGROW>
        cols{end+1} = [iy(a), iy(c)]; %#ok<AGROW>
        vals{end+1} = [1, -1]; %#ok<AGROW>
        b(end+1,1) = -need; %#ok<AGROW>
    end
end

% A binary bend is zero only when the two real port rows agree within 0.5 px.
rows{end+1} = []; cols{end+1} = []; vals{end+1} = {};
% Materialise the small dense row lists into a sparse matrix.
nnzA = sum(cellfun(@numel,vals));
ii = zeros(nnzA,1); jj = zeros(nnzA,1); vv = zeros(nnzA,1);
at = 0;
for k = 1:numel(vals)
    if isempty(vals{k}), continue; end
    n = numel(vals{k}); ids = at+(1:n);
    ii(ids) = rows{k}(:)'; jj(ids) = cols{k}(:); vv(ids) = vals{k}(:);
    at = at + n;
end
A = sparse(ii,jj,vv,numel(b),T);

% Append bend big-M inequalities and deviation equalities.
Ab = sparse(2*M,T); bb = zeros(2*M,1);
Ae = sparse(M,T); be = zeros(M,1);
for e = 1:M
    u = esrc(e); v = edst(e);
    r1 = 2*e-1; r2 = 2*e;
    Ab(r1,iy(u)) = -1; Ab(r1,iy(v)) = Ab(r1,iy(v)) + 1;
    Ab(r1,iz(e)) = -Mbig; bb(r1) = tol + delta(e);
    Ab(r2,iy(u)) = 1; Ab(r2,iy(v)) = Ab(r2,iy(v)) - 1;
    Ab(r2,iz(e)) = -Mbig; bb(r2) = tol - delta(e);
    Ae(e,iy(u)) = -1; Ae(e,iy(v)) = Ae(e,iy(v)) + 1;
    Ae(e,ip(e)) = -1; Ae(e,im(e)) = 1; be(e) = delta(e);
end
A = [A; Ab]; b = [b; bb];
eqA = [eqA; Ae]; eqb = [eqb; be];
if Ngrid > 0
    Egrid = sparse(Ngrid,T);
    for q = 1:Ngrid
        Egrid(q,iy(gridIdx(q))) = 1;
        Egrid(q,iGrid(q)) = -5;
    end
    eqA = [eqA; Egrid];
    eqb = [eqb; -gridOff];
end

% Long edges must not accumulate multiple bends along their dummy chain.
longRows = zeros(0,T);
for k = 1:numel(chains)
    nodes = chains{k};
    if numel(nodes) <= 2, continue; end
    ids = zeros(numel(nodes)-1,1);
    ok = true;
    for q = 1:numel(nodes)-1
        e = edgeId(nodes(q),nodes(q+1));
        if e <= 0, ok = false; break; end
        ids(q) = e;
    end
    if ok
        row = sparse(1,T);
        row(iz(ids)) = 1;
        longRows(end+1,:) = row; %#ok<AGROW>
    end
end
if ~isempty(longRows)
    A = [A; longRows]; b = [b; ones(size(longRows,1),1)];
end

lb = zeros(T,1);
ub = [repmat(Hmax,N,1); ones(M,1); repmat(Hmax,2*M,1); ...
      ones(G,1); repmat(Hmax,Kfan,1); ...
      repmat(ceil((Hmax+max([0;abs(gridOff)]))/5)+5,Ngrid,1)];
intcon = [iz; ig; iGrid];
if Kfan > 0
    Mfan = Hmax + max([0; abs(origOut(fanOrig)); abs(origIn(fanOrig))]) + 500;
    Ag = sparse(2*Kfan,T);
    bg = zeros(2*Kfan,1);
    for q = 1:Kfan
        k = fanOrig(q);
        u = origSrc(k); v = origDst(k);
        os = origOut(k); ot = origIn(k);
        zvar = ig(find(fanGroups == fanGroup(q),1));
        vvar = iv(q);
        % z=0: all targets at or below the source; v=max(0,source-target).
        r = 2*q-1;
        Ag(r,iy(u)) = Ag(r,iy(u)) + 1;
        Ag(r,iy(v)) = Ag(r,iy(v)) - 1;
        Ag(r,vvar) = -1;
        Ag(r,zvar) = -Mfan;
        bg(r) = ot - os;
        % z=1: all targets at or above the source; v=max(0,target-source).
        r = 2*q;
        Ag(r,iy(u)) = Ag(r,iy(u)) - 1;
        Ag(r,iy(v)) = Ag(r,iy(v)) + 1;
        Ag(r,vvar) = -1;
        Ag(r,zvar) = Mfan;
        bg(r) = Mfan + os - ot;
    end
    A = [A; Ag];
    b = [b; bg];
end
opts = optimoptions('intlinprog','Display','off','MaxTime',15, ...
    'RelativeGapTolerance',1e-6);
prob = struct('f',f,'intcon',intcon,'Aineq',A,'bineq',b, ...
    'Aeq',eqA,'beq',eqb,'lb',lb,'ub',ub,'solver','intlinprog', ...
    'options',opts);
try
    [x,~,exitflag] = intlinprog(f,intcon,A,b,eqA,eqb,lb,ub,opts);
catch ME
    info.reason = ['solver error: ' ME.message];
    info.elapsed = toc(t0); y = y0; return;
end
if exitflag <= 0 || isempty(x)
    info.reason = sprintf('exitflag=%d',exitflag);
    info.elapsed = toc(t0); y = y0; return;
end
info.stage1Exit = exitflag;
info.stage1Bends = round(sum(x(iz)));
info.splitGroups = G;
info.splitViolation = sum(x(iv));
info.stage1Elapsed = toc(t0);

% Stage 2 mirrors FinalPositioningProblem: freeze the bend pattern and
% minimise vertical travel and node tops without repeating the binary search.
zfix = round(x(iz));
straight = find(zfix == 0);
A2eq = eqA; b2eq = eqb;
if ~isempty(straight)
    Srows = sparse(numel(straight),T);
    for q = 1:numel(straight)
        e = straight(q);
        Srows(q,iy(esrc(e))) = -1;
        Srows(q,iy(edst(e))) = 1;
    end
    A2eq = [A2eq; Srows];
    b2eq = [b2eq; delta(straight)];
end
lb2 = lb; ub2 = ub;
lb2(iz) = zfix; ub2(iz) = zfix;
gfix = round(x(ig));
lb2(ig) = gfix; ub2(ig) = gfix;
f2 = f; f2(iy) = 10; f2(iz) = 0; f2(ig) = 0;
f2(ip) = 1000; f2(im) = 1000; f2(iv) = 1e4;
if Ngrid > 0
    nfix = round(x(iGrid));
    lb2(iGrid) = nfix; ub2(iGrid) = nfix;
    f2(iGrid) = 0;
end
info.stage2Accepted = false;
try
    [x2,~,ef2] = linprog(f2,A,b,A2eq,b2eq,lb2,ub2, ...
        optimoptions('linprog','Display','off'));
    info.stage2Exit = ef2;
    if ef2 > 0 && ~isempty(x2)
        x = x2; info.stage2Accepted = true;
    end
catch
    info.stage2Exit = -1;
end
info.stage2Elapsed = toc(t0) - info.stage1Elapsed;

cand = round(x(iy),6);
xr = x; xr(iy) = cand;
viol = max([0; A*xr - b; abs(eqA*xr - eqb)]);
info.maxViolation = viol;
if viol > 0.05
    info.reason = sprintf('constraints changed after rounding (violation %.6g)',viol);
    info.elapsed = toc(t0); y = y0; return;
end
info.bendsAfter = nnz(abs((cand(edst)-cand(esrc)) - delta) > 0.5);
info.splitViolationAfter = sum(xr(iv));
info.bendEdges = find(abs((cand(edst)-cand(esrc)) - delta) > 0.5);
info.bendSrc = esrc(info.bendEdges);
info.bendDst = edst(info.bendEdges);
info.firstDelta = delta(1);
info.firstY = [cand(esrc(1)), cand(edst(1))];
if info.bendsAfter > info.bendsBefore
    info.reason = 'did not improve bend count';
    info.elapsed = toc(t0); y = y0; return;
end
y = cand;
info.applied = true;
info.reason = 'intlinprog';
info.elapsed = toc(t0);
end
