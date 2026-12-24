function [routes, stats] = staggeredRoutes(n, sz, x, y, src, dst, outPort, inPort, ...
    outY, inY, fwdIdx, chains, dummyY, outPoint, inPoint, outSide, inSide, opts)
%STAGGEREDROUTES Orthogonal routes for a column-compacted layered placement.
%
%   Unlike a fixed grid channel, each block has its own left coordinate.
%   This router chooses direct, L, Z, multi-row detour or visibility-grid
%   paths against the real block rectangles and already-routed signal nets.
%   It never removes or rewires a signal; the returned cell matches the src/dst
%   index contract used by layeredLayout and applyRoutes.

arguments
    n (1,1) double {mustBeInteger,mustBeNonnegative}
    sz (:,2) double {mustBeReal,mustBeFinite,mustBeNonnegative}
    x (:,1) double {mustBeReal,mustBeFinite}
    y (:,1) double {mustBeReal,mustBeFinite}
    src (:,1) double {mustBeInteger,mustBePositive}
    dst (:,1) double {mustBeInteger,mustBePositive}
    outPort (:,1) double {mustBeInteger,mustBePositive}
    inPort (:,1) double {mustBeInteger,mustBePositive}
    outY (:,1) double {mustBeReal,mustBeFinite}
    inY (:,1) double {mustBeReal,mustBeFinite}
    fwdIdx (:,1) double {mustBeInteger,mustBePositive}
    chains cell
    dummyY (:,1) double {mustBeReal,mustBeFinite}
    outPoint cell = {}
    inPoint cell = {}
    outSide cell = {}
    inSide cell = {}
    opts.Margin (1,1) double {mustBeReal,mustBeFinite,mustBeNonnegative} = 4
    opts.MinLineDistance (1,1) double {mustBeReal,mustBeFinite,mustBePositive} = 5
    opts.EdgeGap (1,1) double {mustBeReal,mustBeFinite,mustBeNonnegative} = 70
    opts.MaxGridNodes (1,1) double {mustBeInteger,mustBePositive} = 12000
end

m = numel(src);
routes = cell(m,1);
stats = struct('routed',0,'fallback',0,'detours',0,'conflicts',0,'combTrees',0,'ripped',0);
if n == 0 || isempty(fwdIdx), return; end
if numel(chains) ~= numel(fwdIdx)
    error('simunanju:staggeredRoutes:Chains','chains must match fwdIdx.');
end
rects = [x(:), y(:), x(:)+sz(:,1), y(:)+sz(:,2)];

keys = [src(fwdIdx), outPort(fwdIdx)];
[~,~,grpActive] = unique(keys,'rows');
grp = zeros(m,1); grp(fwdIdx) = grpActive;
G = max([0; grpActive]);
counts = accumarray(grpActive,1,[G 1]);
sharedGroup = false(G,1);
sharedGroup(counts > 1) = true;
branchX = zeros(G,1);
for g = 1:G
    ids = fwdIdx(grpActive == g);
    u = src(ids(1)); sx = x(u) + sz(u,1);
    dx = min(x(dst(ids)));
    room = dx - sx;
    if room > 8
        branchX(g) = sx + max(2,min(12,floor(room/4)));
    else
        branchX(g) = sx;
    end
end

rowOfChain = cell(numel(fwdIdx),1);
for j = 1:numel(chains)
    nodes = chains{j};
    if numel(nodes) > 2
        rowOfChain{j} = dummyY(nodes(2:end-1)-n);
    end
end

ctx = struct('rects',rects,'x',x,'y',y,'sz',sz,'outY',outY,'inY',inY, ...
    'margin',opts.Margin,'minDist',opts.MinLineDistance,'edgeGap',opts.EdgeGap, ...
    'maxGridNodes',opts.MaxGridNodes,'outPoint',{outPoint},'inPoint',{inPoint}, ...
    'outSide',{outSide},'inSide',{inSide});
p = numel(fwdIdx);
metaK = zeros(p,1); metaJ = zeros(p,1); metaU = zeros(p,1); metaV = zeros(p,1);
metaG = zeros(p,1); metaA = zeros(p,2); metaD = zeros(p,2); metaS = zeros(p,2);
metaOutSide = zeros(p,1); metaInSide = zeros(p,1);
metaPrefix = cell(p,1); metaShared = false(p,1); metaRows = cell(p,1);
valid = false(p,1);
for j = 1:p
    k = fwdIdx(j);
    u = src(k); v = dst(k);
    if u == v || u < 1 || v < 1 || u > n || v > n, continue; end
    g = grp(k);
    shared = sharedGroup(g);
    so = portOffset(ctx.outPoint,u,outPort(k),[sz(u,1),outY(k)]);
    di = portOffset(ctx.inPoint,v,inPort(k),[0,inY(k)]);
    S = [x(u)+so(1), y(u)+so(2)];
    D = [x(v)+di(1), y(v)+di(2)];
    if shared && branchX(g) > S(1)+1e-9
        A = [branchX(g), S(2)];
        prefix = [S; A];
    else
        A = S;
        prefix = S;
        shared = false;
    end
    valid(j) = true; metaK(j)=k; metaJ(j)=j; metaU(j)=u; metaV(j)=v;
    metaG(j)=g; metaA(j,:)=A; metaD(j,:)=D; metaS(j,:)=S;
    metaPrefix{j}=prefix; metaShared(j)=shared; metaRows{j}=rowOfChain{j};
    metaOutSide(j)=sideOf(ctx.outSide,u,outPort(k));
    metaInSide(j)=sideOf(ctx.inSide,v,inPort(k));
end
idxValid = find(valid);
groupIds = unique(metaG(idxValid),'stable');
jobs = cell(numel(groupIds),1);
for q = 1:numel(groupIds)
    jobs{q} = idxValid(metaG(idxValid) == groupIds(q));
end
jobPriority = zeros(numel(jobs),4);
for q = 1:numel(jobs)
    jj = jobs{q};
    jobPriority(q,1) = double(any(abs(metaS(jj,2)-metaD(jj,2)) > 0.5));
    sharedJob = numel(jj) > 1;
    jobPriority(q,2) = double(~sharedJob);
    span = max(abs(metaD(jj,1)-metaS(jj,1)));
    if sharedJob, span = -span; end
    jobPriority(q,3) = span;
    jobPriority(q,4) = min(metaK(jj));
end
[~,jobOrder] = sortrows(jobPriority);
groupComb = false(numel(jobs),1);
groupTrunk = zeros(numel(jobs),4);

scene = zeros(0,5);
for qo = reshape(jobOrder,1,[])
    jj = jobs{qo};
    if numel(jj) >= 3
        chosen = false;
        chosenComb = false;
        iPs = {}; iScore = inf(1,5);
        iOk = false;
        if numel(jj) <= 8
            [iPs,iScore,iOk] = independentRoutes(ctx,jj,metaU,metaV,metaD, ...
                metaA,metaPrefix,metaShared,metaRows,metaG,metaOutSide,metaInSide, ...
                scene,opts.MinLineDistance);
        end
        [vPs,vScore,vTrunk,vOk] = combRoutes(ctx,jj,metaU,metaV,metaS, ...
            metaD,scene,metaG(jj(1)),opts.MinLineDistance);
        if iOk
            Ps = iPs; cscore = iScore; trunkP = zeros(1,4); chosen = true;
        end
        if vOk && vScore(1) == 0 && vScore(2) == 0 && ...
                (~chosen || scoreLess(vScore,cscore))
            Ps = vPs; cscore = vScore; trunkP = vTrunk;
            chosen = true;
            chosenComb = true;
            stats.combTrees = stats.combTrees + 1;
        end
        if chosen
            for m = 1:numel(jj)
                j = jj(m);
                routes{metaK(j)} = Ps{m};
                scene = [scene; toSeg(Ps{m},metaG(j))]; %#ok<AGROW>
                stats.routed = stats.routed + 1;
            end
            groupComb(qo) = chosenComb;
            groupTrunk(qo,:) = trunkP;
            if ~isempty(trunkP) && trunkP(4) > trunkP(2) + 1e-9
                scene = [scene; trunkP, metaG(jj(1))]; %#ok<AGROW>
            end
            if cscore(1) > 0, stats.conflicts = stats.conflicts + 1; end
            continue;
        end
    end
    for j = reshape(jj,1,[])
    k = metaK(j);
    [P,score,usedFallback,usedDetour] = routeEdge(ctx,metaU(j),metaV(j), ...
        metaA(j,:),metaD(j,:),metaPrefix{j},metaShared(j),metaRows{j}, ...
        scene,metaG(j),opts.MinLineDistance,metaOutSide(j),metaInSide(j));
    if isempty(P)
        % A deterministic straight fallback is still orthogonal and will be
        % validated by applyRoutes/treeDefects; never emit a diagonal.
        Q = [metaA(j,:); metaD(j,:)];
        if abs(metaA(j,2)-metaD(j,2)) > 1e-9
            mx = (metaA(j,1)+metaD(j,1))/2;
            Q = [metaA(j,:); mx metaA(j,2); mx metaD(j,2); metaD(j,:)];
        end
        if metaShared(j)
            P = [metaPrefix{j}; Q(2:end,:)];
        else
            P = Q;
        end
        score = [1, 0, 0, 0, 0];
    end
    routes{k} = P;
    scene = [scene; toSeg(P,metaG(j))]; %#ok<AGROW
    stats.routed = stats.routed + 1;
    stats.fallback = stats.fallback + usedFallback;
    stats.detours = stats.detours + usedDetour;
    if score(1) > 0, stats.conflicts = stats.conflicts + 1; end
    end
end

% Rip-up and reinsert the nets that still participate in a crossing/overlap.
% This removes the greedy-order blind spot: a route chosen before the rest of
% the scene existed is free to move once the other nets have claimed their
% corridors. Only strict improvement of the route's own lexicographic score
% against the fixed remainder is accepted, so total crossings cannot regress.
stats.ripped = 0;
if numel(idxValid) <= 80
    maxPasses = 2;
    for pass = 1:maxPasses
        bad = routeConflicts(routes,metaK,metaG,jobs,groupTrunk,opts.MinLineDistance);
        if ~any(bad), break; end
        badJobs = false(numel(jobs),1);
        for q = 1:numel(jobs), badJobs(q) = any(bad(jobs{q})); end
        improved = false;
        for q = reshape(find(badJobs),1,[])
            jj = jobs{q}; g = metaG(jj(1));
            otherScene = sceneForJobs(routes,metaK,metaG,jobs,groupTrunk,q);
            if numel(jj) >= 3
                oldMat = zeros(numel(jj),5);
                for m = 1:numel(jj)
                    oldMat(m,:) = edgeScore(routes{metaK(jj(m))},otherScene,g, ...
                        opts.MinLineDistance);
                end
                oldGroup = [double(any(oldMat(:,1)>0)), sum(oldMat(:,2)), ...
                    sum(oldMat(:,3)), sum(oldMat(:,4)), sum(oldMat(:,5))];
                accepted = false;
                [vPs,vScore,vTrunk,vOk] = combRoutes(ctx,jj,metaU,metaV,metaS, ...
                    metaD,otherScene,g,opts.MinLineDistance);
                if vOk && scoreLess(vScore,oldGroup)
                    newPs = vPs; newTrunk = vTrunk; accepted = true;
                end
                if accepted
                    for m = 1:numel(jj)
                        routes{metaK(jj(m))} = newPs{m};
                    end
                    groupTrunk(q,:) = newTrunk;
                    groupComb(q) = true;
                    stats.ripped = stats.ripped + 1;
                    improved = true;
                    continue;
                end
                if groupComb(q), continue; end
            end
            for j = reshape(jj,1,[])
                if ~bad(j), continue; end
                k = metaK(j);
                sceneJ = sceneForJobs(routes,metaK,metaG,jobs,groupTrunk,q);
                oldP = routes{k};
                oldScore = edgeScore(oldP,sceneJ,metaG(j),opts.MinLineDistance);
                [newP,newScore] = routeEdge(ctx,metaU(j),metaV(j),metaA(j,:), ...
                    metaD(j,:),metaPrefix{j},metaShared(j),metaRows{j}, ...
                    sceneJ,metaG(j),opts.MinLineDistance,metaOutSide(j),metaInSide(j));
                if ~isempty(newP) && scoreLess(newScore,oldScore)
                    routes{k} = newP;
                    stats.ripped = stats.ripped + 1;
                    improved = true;
                end
            end
        end
        if ~improved, break; end
    end
end
end

function bad = routeConflicts(routes,metaK,metaG,jobs,groupTrunk,minDist)
bad = false(numel(metaK),1);
for a = 1:numel(jobs)-1
    ja = jobs{a}; ga = metaG(ja(1));
    Ea = jobSegments(routes,metaK,ja,ga,groupTrunk(a,:));
    if isempty(Ea), continue; end
    for b = a+1:numel(jobs)
        jb = jobs{b}; gb = metaG(jb(1));
        if ga == gb, continue; end
        Eb = jobSegments(routes,metaK,jb,gb,groupTrunk(b,:));
        if isempty(Eb), continue; end
        cr = 0; cf = 0;
        for s = 1:size(Ea,1)
            cr = cr + segmentCrossScene(Ea(s,:),Eb,-1);
            nl = segmentNearScene(Ea(s,:),Eb,-1,minDist);
            cf = cf + nl;
        end
        if cr > 0 || cf > 0.5
            bad(ja) = true; bad(jb) = true;
        end
    end
end
end

function E = jobSegments(routes,metaK,jj,g,trunk)
E = zeros(0,5);
for j = reshape(jj,1,[])
    P = routes{metaK(j)};
    if isempty(P), continue; end
    E = [E; toSeg(P,g)]; %#ok<AGROW>
end
if numel(trunk) == 4 && trunk(4) > trunk(2) + 1e-9
    E(end+1,:) = [trunk, g];
end
end

function scene = sceneForJobs(routes,metaK,metaG,jobs,groupTrunk,skipJob)
scene = zeros(0,5);
for q = 1:numel(jobs)
    if q == skipJob, continue; end
    jj = jobs{q}; g = metaG(jj(1));
    scene = [scene; jobSegments(routes,metaK,jj,g,groupTrunk(q,:))]; %#ok<AGROW>
end
end

function s = edgeScore(P,scene,net,minDist)
conflict = conflictLengthWithScene(P,scene,net,minDist);
crossings = countWithScene(P,scene,net);
s = [double(conflict > 0.5), crossings, conflict, polyBends(P), polyTravel(P)];
end

function off = portOffset(points,node,port,fallback)
off = fallback;
if isempty(points) || node < 1 || node > numel(points), return; end
p = points{node};
if isempty(p) || port < 1 || port > size(p,1), return; end
if all(isfinite(p(port,:)))
    off = p(port,:);
end
end

function side = sideOf(points,node,port)
side = 0;
if isempty(points) || node < 1 || node > numel(points), return; end
p = points{node};
if isempty(p) || port < 1 || port > numel(p), return; end
side = double(p(port));
end

function [best,bestScore,usedFallback,usedDetour] = routeEdge(ctx,u,v,A,D,prefix, ...
    shared,chainRows,scene,net,minDist,srcSide,dstSide)
if nargin < 13, srcSide = 0; dstSide = 0; end
usedFallback = 0; usedDetour = 0;
rectsE = ctx.rects;
rectsE(:,[1 3]) = rectsE(:,[1 3]) + [-ctx.margin ctx.margin];
rectsE(:,[2 4]) = rectsE(:,[2 4]) + [-ctx.margin ctx.margin];
% Own endpoints may be approached along their boundary, but never through
% their interior. Other blocks keep the full routing margin.
rectsE(u,:) = ctx.rects(u,:);
rectsE(v,:) = ctx.rects(v,:);

best = []; bestScore = inf(1,5);
simple = {};
if abs(A(2)-D(2)) < 1e-9
    simple{end+1,1} = [A; D]; %#ok<AGROW>
end
vfirst = [A; A(1) D(2); D];
hfirst = [A; D(1) A(2); D];
% Prefer the L whose final segment enters the real port side. This avoids
% Simulink's extra implicit port-stub turn on top/bottom and inverted ports.
srcH = ismember(srcSide,[1 2]);
dstH = ismember(dstSide,[1 2]);
if (ismember(dstSide,[3 4]) && ~dstH) || (srcH && ~dstH)
    simple{end+1,1} = hfirst; %#ok<AGROW>
    simple{end+1,1} = vfirst; %#ok<AGROW>
else
    simple{end+1,1} = vfirst; %#ok<AGROW>
    simple{end+1,1} = hfirst; %#ok<AGROW>
end
lanes = candidateLanes(A,D,rectsE,ctx.margin);
for lx = reshape(lanes,1,[])
    simple{end+1,1} = [A; lx A(2); lx D(2); D]; %#ok<AGROW>
end
[best,bestScore] = consumeCandidates(best,bestScore,simple,prefix,shared, ...
    rectsE,scene,net,minDist);
needMore = isempty(best) || bestScore(1) > 0 || bestScore(2) > 0;
dbg = ~isempty(getenv('SNJ_DEBUG_COMB')) && abs(A(2)-D(2)) < 0.1 && D(1)-A(1) > 250;
if dbg
    fprintf('  routeEdge A=%s D=%s simple=%d bestEmpty=%d\n',mat2str(A),mat2str(D),numel(simple),isempty(best));
end
if needMore
    detours = detourCandidates(ctx,A,D,rectsE,lanes,chainRows);
    if dbg, fprintf('    detours=%d\n',numel(detours)); end
    if ~isempty(detours)
        usedDetour = 1;
        before = bestScore;
        [best,bestScore] = consumeCandidates(best,bestScore,detours,prefix, ...
            shared,rectsE,scene,net,minDist);
        if isempty(before), usedDetour = 0; end
    end
end
needMore = isempty(best) || bestScore(1) > 0 || bestScore(2) > 0;
if needMore && size(rectsE,1) <= 160
    Q = astarRoute(A,D,rectsE,scene,net,ctx,max(minDist,5));
    if dbg
        fprintf('    astar=%d Q=%s clear=%d ortho=%d\n',size(Q,1),mat2str(Q), ...
            ~isempty(Q)*polyClear(Q,rectsE),~isempty(Q)*isOrthogonal(Q));
    end
    if ~isempty(Q)
        usedFallback = 1;
        [best,bestScore] = consumeCandidates(best,bestScore,{Q},prefix, ...
            shared,rectsE,scene,net,minDist);
    end
end
if dbg
    fprintf('    routeEdge bestScore=%s P=%s\n',mat2str(bestScore),mat2str(best));
end
end

function [bestPs,bestScore,bestTrunk,ok] = hcombRoutes(ctx,jj,metaU,metaV, ...
    metaS,metaD,scene,g,minDist)
% Horizontal-trunk fanout tree. A clear trunk row reaches every branch
% column; each target then drops vertically (or uses a short stub). This is
% the tree geometry Simulink counts with the fewest bends per handle.
bestPs = {}; bestScore = inf(1,5); bestTrunk = zeros(1,4); ok = false;
if numel(jj) < 2 || numel(unique(metaU(jj))) ~= 1, return; end
S = metaS(jj(1),:); T = metaD(jj,:);
sx = S(1); sy = S(2);
rectsAll = ctx.rects;
rectsAll(:,[1 3]) = rectsAll(:,[1 3]) + [-ctx.margin ctx.margin];
rectsAll(:,[2 4]) = rectsAll(:,[2 4]) + [-ctx.margin ctx.margin];
u0 = metaU(jj(1));
rectsAll(u0,:) = ctx.rects(u0,:);
baseTop = min(ctx.y);
baseBot = max(ctx.y + ctx.sz(:,2));
edgeY = sort([rectsAll(:,2); rectsAll(:,4); sy]);
rows = unique(round([sy; edgeY; (edgeY(1:end-1)+edgeY(2:end))/2]*1e6)/1e6);
rows = rows(rows >= baseTop-8 & rows <= baseBot+8);
if numel(rows) > 22
    keep = unique([1; numel(rows); ...
        reshape(round(linspace(1,numel(rows),18)),[],1); ...
        reshape(find(abs(rows-sy) == min(abs(rows-sy)),1),[],1)]);
    rows = rows(keep);
end
xlo = sx + max(2,ctx.margin/2);
xhi = min(T(:,1)) - max(2,ctx.margin/2);
if xhi <= xlo, return; end
xpool = [xlo; xhi; linspace(xlo,xhi,5).'; ctx.rects(:,1); ctx.rects(:,3)];
xpool = xpool(xpool >= xlo-1e-9 & xpool <= xhi+1e-9);
xpool = unique(round(xpool*1e6)/1e6);
if numel(xpool) > 14
    xpool = xpool(unique(round(linspace(1,numel(xpool),14))));
end

for yT = reshape(rows,1,[])
    if abs(yT-sy) < 0.5
        x0list = sx;
    else
        x0list = zeros(0,1);
        for x0 = reshape(xpool,1,[])
            C = [S; x0 sy; x0 yT];
            if polyClear(C,rectsAll), x0list(end+1,1) = x0; end %#ok<AGROW>
        end
        if isempty(x0list), continue; end
        if numel(x0list) > 6
            x0list = x0list(unique(round(linspace(1,numel(x0list),6))));
        end
    end
    for x0 = reshape(x0list,1,[])
        options = cell(numel(jj),1);
        validRow = true;
        for m = 1:numel(jj)
            j = jj(m); v = metaV(j); D = T(m,:);
            rectsB = rectsAll; rectsB(v,:) = ctx.rects(v,:);
            if D(1) < x0 - 1e-6, validRow = false; break; end
            leads = [0 4 8 12 16 24];
            cand = D(1) - leads;
            cand = [cand, max(x0, D(1)-40), x0]; %#ok<AGROW>
            boundX = unique([rectsB(:,1); rectsB(:,3)]);
            boundX = boundX(boundX >= x0-1e-9 & boundX <= D(1)+1e-9);
            cand = [cand, boundX.']; %#ok<AGROW>
            cand = unique(round(cand*1e6)/1e6);
            cand = cand(cand >= x0-1e-9 & cand <= D(1)+1e-9);
            clr = zeros(0,1); bend = zeros(0,1); blen = zeros(0,1);
            for x = reshape(cand,1,[])
                if ~segmentClear([x yT],[x D(2)],rectsB), continue; end
                if abs(x-D(1)) > 1e-7 && ...
                        ~segmentClear([x D(2)],[D(1) D(2)],rectsB)
                    continue;
                end
                clr(end+1,1) = x; %#ok<AGROW>
                bend(end+1,1) = double(abs(x-D(1))>1e-7 && abs(yT-D(2))>0.5); %#ok<AGROW>
                blen(end+1,1) = abs(D(1)-x) + abs(D(2)-yT); %#ok<AGROW>
            end
            if isempty(clr), validRow = false; break; end
            [~,o] = sortrows([bend, blen, -clr]);
            clr = clr(o); bend = bend(o); blen = blen(o);
            % Keep the straightest option plus one farthest-left alternative
            % for avoiding another signal tree without adding a detour row.
            pick = 1;
            if numel(clr) > 1 && clr(end) < clr(1) - 1e-6
                pick(end+1,1) = numel(clr);
            end
            options{m} = struct('x',clr(pick),'bend',bend(pick),'len',blen(pick));
        end
        if ~validRow, continue; end
        % Small Cartesian product; at most 2^4 for the models this targets.
        combos = {zeros(1,0)};
        for m = 1:numel(jj)
            opts = options{m};
            nxt = cell(numel(combos)*numel(opts.x),1); at = 0;
            for c = 1:numel(combos)
                for q = 1:numel(opts.x)
                    at = at + 1;
                    nxt{at} = [combos{c}, q];
                end
            end
            combos = nxt;
            if numel(combos) > 64, break; end
        end
        for ci = 1:numel(combos)
            idx = combos{ci};
            if numel(idx) ~= numel(jj), continue; end
            xs = zeros(1,numel(jj)); bends = zeros(1,numel(jj));
            lens = zeros(1,numel(jj));
            for m = 1:numel(jj)
                xs(m) = options{m}.x(idx(m));
                bends(m) = options{m}.bend(idx(m));
                lens(m) = options{m}.len(idx(m));
            end
            maxX = max(xs);
            if ~segmentClear([x0 yT],[maxX yT],rectsAll), continue; end
            if abs(yT-sy) < 0.5
                C = S; rootBend = 0;
            else
                C = [S; x0 sy; x0 yT];
                rootBend = double(maxX > x0+0.5)*2 + double(maxX <= x0+0.5);
            end
            Ps = cell(numel(jj),1); mats = zeros(numel(jj),5);
            okc = true;
            for m = 1:numel(jj)
                j = jj(m); u = metaU(j); v = metaV(j); D = T(m,:);
                P = simplifyPoly([C; xs(m) yT; xs(m) D(2); D],false);
                rectsE = edgeRects(ctx,u,v);
                if size(P,1) < 2 || ~isOrthogonal(P) || ~polyClear(P,rectsE)
                    okc = false; break;
                end
                mats(m,:) = edgeScore(P,scene,g,minDist);
                Ps{m} = P;
            end
            if ~okc, continue; end
            trC = zeros(0,5);
            if maxX > x0+0.5, trC(end+1,:) = [x0 yT maxX yT g]; end
            if abs(yT-sy) > 0.5
                trC(end+1,:) = [sx sy x0 sy g];
                trC(end+1,:) = [x0 sy x0 yT g];
            end
            trCross = 0; trConf = 0;
            for t = 1:size(trC,1)
                trCross = trCross + segmentCrossScene(trC(t,:),scene,-1);
                nl = segmentNearScene(trC(t,:),scene,-1,minDist);
                trConf = trConf + nl;
            end
            straddle = any(T(:,2) < yT-0.5) && any(T(:,2) > yT+0.5);
            treeBends = rootBend + sum(bends);
            if straddle
                % Branches leaving a trunk in both vertical directions cannot
                % share one orthogonal prefix in the existing Simulink tree:
                % the fixed child hierarchy pays one turn per side.
                treeBends = treeBends + numel(jj) + 1;
            end
            treeLen = abs(x0-sx) + abs(yT-sy) + max(0,maxX-x0) + sum(lens);
            sc = [double(any(mats(:,1)>0) || trConf > 0.5), ...
                sum(mats(:,2))+trCross, sum(mats(:,3))+trConf, ...
                treeBends, treeLen];
            if scoreLess(sc,bestScore)
                bestScore = sc; bestPs = Ps; bestTrunk = zeros(1,4); ok = true;
            end
        end
    end
end
end

function [Ps,score,ok] = independentRoutes(ctx,jj,metaU,metaV,metaD, ...
    metaA,metaPrefix,metaShared,metaRows,metaG,metaOutSide,metaInSide,scene,minDist)
% Route each fan branch independently from the same source port. This lets
% one branch take the clear horizontal-first L while another takes a vertical
% stem, without changing Simulink's existing line-tree ownership.
Ps = cell(numel(jj),1);
mats = zeros(numel(jj),5);
ok = true;
for m = 1:numel(jj)
    j = jj(m);
    [P,s,~,~] = routeEdge(ctx,metaU(j),metaV(j),metaA(j,:),metaD(j,:), ...
        metaPrefix{j},metaShared(j),metaRows{j},scene, ...
        metaG(j),minDist,metaOutSide(j),metaInSide(j));
    if isempty(P)
        ok = false;
        score = inf(1,5);
        return;
    end
    Ps{m} = P;
    mats(m,:) = s;
    prefixLen = size(metaPrefix{j},1);
    if prefixLen >= 1 && size(P,1) >= prefixLen
        suffix = P(prefixLen:end,:);
        mats(m,4) = polyBends(suffix);
        mats(m,5) = polyTravel(suffix);
    end
end
score = [double(any(mats(:,1) > 0)), sum(mats(:,2)), ...
    sum(mats(:,3)), sum(mats(:,4)), sum(mats(:,5))];
if ~isempty(jj)
    score(5) = score(5) + polyTravel(metaPrefix{jj(1)});
end
end

function [bestPs,bestScore,bestTrunk,ok] = combRoutes(ctx,jj,metaU,metaV,metaS, ...
    metaD,scene,g,minDist)
bestPs = {}; bestScore = inf(1,5); bestTrunk = zeros(1,4); ok = false;
if numel(jj) < 2 || numel(unique(metaU(jj))) ~= 1, return; end
S = metaS(jj(1),:); T = metaD(jj,:);
lo = S(1) + max(2,ctx.margin/2);
hi = min(T(:,1)) - max(2,ctx.margin/2);
if hi <= lo, return; end
pool = [lo; hi; ctx.rects(:,1); ctx.rects(:,3); linspace(lo,hi,7).'];
pool = pool(pool >= lo-1e-9 & pool <= hi+1e-9);
pool = unique(round(pool*1e6)/1e6);
if numel(pool) > 1
    pool = unique([pool; (pool(1:end-1)+pool(2:end))/2]);
end
trunkRects = ctx.rects;
trunkRects(:,[1 3]) = trunkRects(:,[1 3]) + [-ctx.margin ctx.margin];
trunkRects(:,[2 4]) = trunkRects(:,[2 4]) + [-ctx.margin ctx.margin];
u0 = metaU(jj(1));
trunkRects(u0,:) = ctx.rects(u0,:);
yLo = min([S(2); T(:,2)]); yHi = max([S(2); T(:,2)]);
clearX = zeros(0,1);
for x = reshape(pool,1,[])
    if segmentClear([x yLo],[x yHi],trunkRects)
        clearX(end+1,1) = x; %#ok<AGROW>
    end
end
if isempty(clearX), return; end
if ~isempty(getenv('SNJ_DEBUG_COMB'))
    fprintf('COMB g=%d S=%s T=%s clearX=%s\n',g,mat2str(S),mat2str(T),mat2str(clearX.'));
end
if numel(clearX) > 18
    take = unique(round(linspace(1,numel(clearX),18)));
    clearX = clearX(take);
end

% First try the complete comb (every horizontal branch straight). If some
% branches are blocked, keep the least-blocked trunks and route only those
% branches with the complete obstacle-aware single-edge router.
blocked = zeros(numel(clearX),1);
for k = 1:numel(clearX)
    x = clearX(k);
    for m = 1:numel(jj)
        j = jj(m); u = metaU(j); v = metaV(j);
        rectsE = edgeRects(ctx,u,v);
        P = simplifyPoly([S; x S(2); x T(m,2); T(m,:)],true);
        badHere = size(P,1) < 2 || ~isOrthogonal(P) || ~polyClear(P,rectsE);
        if ~badHere
            s0 = edgeScore(P,scene,g,minDist);
            badHere = s0(1) > 0 || s0(2) > 0;
        end
        if badHere
            blocked(k) = blocked(k) + 1;
        end
    end
end
[bs,ord] = sort(blocked);
if ~isempty(getenv('SNJ_DEBUG_COMB'))
    fprintf('  blocked=%s\n',mat2str(blocked.'));
end
if bs(1) == 0
    tries = min(8,numel(ord));
else
    tries = min(10,numel(ord));
end
for pass = 1:tries
    k = ord(pass);
    if bs(1) == 0 && blocked(k) > 0, break; end
    x = clearX(k);
    Ps = cell(numel(jj),1); mats = zeros(numel(jj),5); okx = true;
    for m = 1:numel(jj)
        j = jj(m); u = metaU(j); v = metaV(j);
        rectsE = edgeRects(ctx,u,v);
        P = simplifyPoly([S; x S(2); x T(m,2); T(m,:)],true);
        badHere = size(P,1) < 2 || ~isOrthogonal(P) || ~polyClear(P,rectsE);
        if ~badHere
            s0 = edgeScore(P,scene,g,minDist);
            badHere = s0(1) > 0 || s0(2) > 0;
        end
        if badHere
            J = [x, T(m,2)];
            [Pj,~] = routeEdge(ctx,u,v,J,T(m,:),J,false,[],scene,g,minDist,0,0);
            if isempty(Pj)
                if ~isempty(getenv('SNJ_DEBUG_COMB'))
                    fprintf('  comb branch empty x=%g target=%g,%g\n',x,T(m,1),T(m,2));
                end
                okx = false; break;
            end
            P = simplifyPoly([S; x S(2); J; Pj(2:end,:)],true);
            if size(P,1) < 2 || ~isOrthogonal(P) || ~polyClear(P,rectsE)
                if ~isempty(getenv('SNJ_DEBUG_COMB'))
                    fprintf('  comb full blocked x=%g target=%g,%g P=%s Pj=%s\n',x,T(m,1),T(m,2),mat2str(P),mat2str(Pj));
                end
                okx = false; break;
            end
        end
        mats(m,:) = edgeScore(P,scene,g,minDist);
        Ps{m} = P;
    end
    if ~okx, continue; end
    trunkP = [x yLo; x yHi];
    trCross = countWithScene(trunkP,scene,g);
    trConf = conflictLengthWithScene(trunkP,scene,g,minDist);
    sc = [double(any(mats(:,1)>0) || trConf > 0.5), ...
        sum(mats(:,2))+trCross, sum(mats(:,3))+trConf, ...
        sum(mats(:,4)), sum(mats(:,5))];
    if scoreLess(sc,bestScore)
        bestScore = sc; bestPs = Ps; bestTrunk = [x yLo x yHi]; ok = true;
    end
end
end

function rectsE = edgeRects(ctx,u,v)
rectsE = ctx.rects;
rectsE(:,[1 3]) = rectsE(:,[1 3]) + [-ctx.margin ctx.margin];
rectsE(:,[2 4]) = rectsE(:,[2 4]) + [-ctx.margin ctx.margin];
rectsE(u,:) = ctx.rects(u,:);
rectsE(v,:) = ctx.rects(v,:);
end

function [best,bestScore] = consumeCandidates(best,bestScore,cands,prefix, ...
    shared,rectsE,scene,net,minDist)
for c = 1:numel(cands)
    Q = cands{c};
    if shared
        P = [prefix; Q(2:end,:)];
    else
        P = Q;
    end
    P = simplifyPoly(P, shared);
    if size(P,1) < 2 || ~isOrthogonal(P) || ~polyClear(P,rectsE)
        continue;
    end
    conflict = conflictLengthWithScene(P,scene,net,minDist);
    crossings = countWithScene(P,scene,net);
    if shared
        prefixLen = size(prefix,1);
        if prefixLen >= 1 && size(P,1) >= prefixLen
            suffix = P(prefixLen:end,:);
            score = [double(conflict > 0.5), crossings, conflict, ...
                polyBends(suffix), polyTravel(suffix)];
        else
            score = [double(conflict > 0.5), crossings, conflict, polyBends(P), polyTravel(P)];
        end
    else
        score = [double(conflict > 0.5), crossings, conflict, polyBends(P), polyTravel(P)];
    end
    if scoreLess(score,bestScore)
        best = P; bestScore = score;
    end
end
end

function lanes = candidateLanes(A,D,rectsE,margin)
lanes = zeros(0,1);
if D(1) <= A(1) + 2*margin, return; end
lo = A(1) + max(2,margin/2);
hi = D(1) - max(2,margin/2);
pool = [lo; hi; rectsE(:,1); rectsE(:,3); linspace(lo,hi,5).'];
keep = pool > lo+0.25 & pool < hi-0.25;
pool = pool(keep);
if isempty(pool), pool = [lo; hi]; end
pool = unique(round(pool*1e6)/1e6);
mids = (pool(1:end-1)+pool(2:end))/2;
pool = unique([lo; hi; pool; mids]);
mid = (A(1)+D(1))/2;
lanes = pool(abs(pool-mid) <= 1e9);
% Prefer diverse lanes instead of hundreds of near-identical positions.
if numel(lanes) > 36
    [~,oa] = sort(abs(lanes-A(1))); [~,om] = sort(abs(lanes-mid));
    [~,od] = sort(abs(lanes-D(1)));
    pick = unique([oa(1:min(10,end)); om(1:min(16,end)); od(1:min(10,end))]);
    lanes = lanes(pick);
end
end

function rows = candidateRows(ctx,A,D,rectsE,chainRows)
base = [A(2); D(2)];
base = [base; chainRows(:)];
bounds = sort([rectsE(:,2); rectsE(:,4)]);
edgeRows = [rectsE(:,2); rectsE(:,4)];
mids = (bounds(1:end-1)+bounds(2:end))/2;
pool = unique(round([base; edgeRows; mids]*1e6)/1e6);
low = min([A(2); D(2); rectsE(:,2)]) - 40;
high = max([A(2); D(2); rectsE(:,4)]) + 40;
pool = pool(pool >= low & pool <= high);
if numel(pool) > 28
    midY = (A(2)+D(2))/2;
    [~,o1] = sort(abs(pool-A(2))); [~,o2] = sort(abs(pool-D(2)));
    [~,o3] = sort(abs(pool-midY));
    pick = unique([o1(1:min(8,end)); o2(1:min(8,end)); o3(1:min(8,end))]);
    rows = unique([base; pool(pick)]);
else
    rows = pool;
end
end

function cands = detourCandidates(ctx,A,D,rectsE,lanes,chainRows)
cands = {};
if D(1) <= A(1) + 2*ctx.margin, return; end
lo = A(1) + max(2,ctx.margin/2); hi = D(1) - max(2,ctx.margin/2);
pool = [lo; hi; rectsE(:,1); rectsE(:,3)];
pool = pool(pool >= lo & pool <= hi);
pool = unique([pool; (pool(1:end-1)+pool(2:end))/2]);
lanes = unique([lanes(:); pool]);
rows = candidateRows(ctx,A,D,rectsE,chainRows);
for r = reshape(rows,1,[])
    x0 = zeros(0,1); x1 = zeros(0,1);
    for lx = reshape(lanes,1,[])
        if segmentClear([A(1) A(2)],[lx A(2)],rectsE) && ...
                segmentClear([lx A(2)],[lx r],rectsE)
            x0(end+1,1) = lx; %#ok<AGROW>
        end
        if segmentClear([lx r],[lx D(2)],rectsE) && ...
                segmentClear([lx D(2)],[D(1) D(2)],rectsE)
            x1(end+1,1) = lx; %#ok<AGROW>
        end
    end
    if isempty(x0) || isempty(x1), continue; end
    x0 = trimLanes(x0,A(1),6);
    x1 = trimLanes(x1,D(1),6);
    for a = reshape(x0,1,[])
        for b = reshape(x1,1,[])
            if abs(a-b) < 0.5, continue; end
            if segmentClear([a r],[b r],rectsE)
                cands{end+1,1} = [A; a A(2); a r; b r; b D(2); D]; %#ok<AGROW>
            end
        end
    end
end
end

function v = trimLanes(v,anchor,count)
if numel(v) <= count, return; end
[~,o] = sort(abs(v-anchor));
v = v(o(1:count));
end

function Q = astarRoute(A,D,rectsE,scene,net,ctx,minDist)
Q = zeros(0,2);
if D(1) <= A(1) + 1e-9, return; end
xs = [A(1); D(1)];
ys = [A(2); D(2)];
loX = A(1); hiX = D(1);
for r = 1:size(rectsE,1)
    if rectsE(r,3) < loX-1 || rectsE(r,1) > hiX+1, continue; end
    xs(end+1,1) = max(loX,rectsE(r,1)); %#ok<AGROW>
    xs(end+1,1) = min(hiX,rectsE(r,3)); %#ok<AGROW>
    ys(end+1,1) = rectsE(r,2); ys(end+1,1) = rectsE(r,4); %#ok<AGROW>
end
xs = uniqueRounded(xs,0.1); ys = uniqueRounded(ys,0.1);
padY = max(24,ctx.margin*4);
ys = [min(ys)-padY; ys; max(ys)+padY];
ys = uniqueRounded(ys,0.1);
if numel(xs)*numel(ys) > ctx.maxGridNodes
    % Keep exact endpoints, the middle, and the nearest obstacle boundaries.
    xs = thinCoords(xs,A(1),D(1),40);
    ys = thinCoords(ys,A(2),D(2),90);
end
nx = numel(xs); ny = numel(ys);
if nx*ny > ctx.maxGridNodes, return; end
[XX,YY] = meshgrid(xs,ys);
blocked = false(ny,nx);
for r = 1:size(rectsE,1)
    blocked = blocked | ...
        (XX > rectsE(r,1)+1e-7 & XX < rectsE(r,3)-1e-7 & ...
         YY > rectsE(r,2)+1e-7 & YY < rectsE(r,4)-1e-7);
end
ia = find(abs(xs-A(1))<1e-7,1); ja = find(abs(ys-A(2))<1e-7,1);
id = find(abs(xs-D(1))<1e-7,1); jd = find(abs(ys-D(2))<1e-7,1);
if isempty(ia)||isempty(ja)||isempty(id)||isempty(jd), return; end
blocked(ja,ia) = false; blocked(jd,id) = false;
V = nx*ny;
startState = 2*V + 1;
cost = inf(2*V+1,1); pred = zeros(2*V+1,1);
cost(startState) = 0;
heapS = startState; heapC = 0;
found = 0;
while ~isempty(heapS)
    [st,base,heapS,heapC] = heapPop(heapS,heapC);
    if base > cost(st)+1e-9, continue; end
    if st == startState
        node = (ja-1)*nx + ia;
        dirPrev = 0;
    else
        node = mod(st-1,V)+1;
        dirPrev = floor((st-1)/V)+1;
    end
    ix = mod(node-1,nx)+1; iy = floor((node-1)/nx)+1;
    if ix == id && iy == jd
        found = st; break;
    end
    moves = [ix+1 iy 1; ix-1 iy 1; ix iy+1 2; ix iy-1 2];
    for q = 1:4
        jx = moves(q,1); jy = moves(q,2); dirNew = moves(q,3);
        if jx < 1 || jx > nx || jy < 1 || jy > ny, continue; end
        if blocked(jy,jx), continue; end
        nn = (jy-1)*nx + jx;
        seg = [XX(iy,ix) YY(iy,ix) XX(jy,jx) YY(jy,jx)];
        if ~segmentClear(seg(1:2),seg(3:4),rectsE), continue; end
        len = abs(seg(3)-seg(1)) + abs(seg(4)-seg(2));
        cr = segmentCrossScene(seg,scene,net);
        [nl,touch] = segmentNearScene(seg,scene,net,minDist);
        bend = double(dirPrev ~= 0 && dirPrev ~= dirNew) * 80;
        step = len + bend + 1e6*cr + 1e12*double(touch) + 1e3*nl;
        ns = (dirNew-1)*V + nn;
        nc = base + step;
        if nc + 1e-9 < cost(ns)
            cost(ns) = nc; pred(ns) = st;
            [heapS,heapC] = heapPush(heapS,heapC,ns,nc);
        end
    end
end
if ~found, return; end
pts = zeros(0,2);
st = found;
while st ~= startState && st > 0
    node = mod(st-1,V)+1;
    ix = mod(node-1,nx)+1; iy = floor((node-1)/nx)+1;
    pts(end+1,:) = [XX(iy,ix) YY(iy,ix)]; %#ok<AGROW>
    st = pred(st);
end
pts(end+1,:) = A; %#ok<AGROW>
Q = simplifyPoly(flipud(pts),false);
end

function xs = uniqueRounded(v,tol)
v = sort(v(:));
if isempty(v), xs = v; return; end
keep = [true; diff(v) > tol];
xs = v(keep);
end

function v = addMidpoints(v,lo,hi)
v = uniqueRounded([lo; v(v>=lo & v<=hi); hi],0.1);
if numel(v) < 2, return; end
mid = (v(1:end-1)+v(2:end))/2;
v = uniqueRounded([v; mid],0.1);
end

function v = thinCoords(v,a,b,limit)
if numel(v) <= limit, return; end
anchor = [a, b, (a+b)/2];
take = false(size(v));
for k = 1:numel(anchor)
    [~,o] = sort(abs(v-anchor(k)));
    take(o(1:min(ceil(limit/3),end))) = true;
end
take(1) = true; take(end) = true;
v = v(take);
end

function [hs,hc] = heapPush(hs,hc,s,c)
hs(end+1,1) = s; hc(end+1,1) = c;
i = numel(hs);
while i > 1
    p = floor(i/2);
    if hc(p) <= hc(i), break; end
    tmp = hs(p); hs(p) = hs(i); hs(i) = tmp;
    tmp = hc(p); hc(p) = hc(i); hc(i) = tmp;
    i = p;
end
end

function [s,c,hs,hc] = heapPop(hs,hc)
s = hs(1); c = hc(1);
n = numel(hs);
if n == 1
    hs = zeros(0,1); hc = zeros(0,1); return;
end
hs(1) = hs(n); hc(1) = hc(n); hs(n) = []; hc(n) = [];
i = 1;
while true
    l = 2*i; r = l+1; best = i;
    if l <= numel(hs) && hc(l) < hc(best), best = l; end
    if r <= numel(hs) && hc(r) < hc(best), best = r; end
    if best == i, break; end
    tmp = hs(i); hs(i) = hs(best); hs(best) = tmp;
    tmp = hc(i); hc(i) = hc(best); hc(best) = tmp;
    i = best;
end
end

function tf = polyClear(P,rectsE)
tf = true;
for k = 1:size(P,1)-1
    if ~segmentClear(P(k,:),P(k+1,:),rectsE)
        tf = false; return;
    end
end
end

function tf = segmentClear(a,b,rectsE)
tf = false;
tol = 1e-7;
if abs(a(2)-b(2)) <= tol
    lo = min(a(1),b(1)); hi = max(a(1),b(1));
    hit = rectsE(:,2)+tol < a(2) & a(2) < rectsE(:,4)-tol & ...
          min(hi,rectsE(:,3))-max(lo,rectsE(:,1)) > tol;
    tf = ~any(hit);
elseif abs(a(1)-b(1)) <= tol
    lo = min(a(2),b(2)); hi = max(a(2),b(2));
    hit = rectsE(:,1)+tol < a(1) & a(1) < rectsE(:,3)-tol & ...
          min(hi,rectsE(:,4))-max(lo,rectsE(:,2)) > tol;
    tf = ~any(hit);
end
end

function tf = isOrthogonal(P)
d = diff(P,1,1);
tf = all(abs(d(:,1)) <= 1e-7 | abs(d(:,2)) <= 1e-7);
end

function Q = simplifyPoly(P,keepJunction)
if size(P,1) < 2, Q = P; return; end
Q = P([true;any(abs(diff(P,1,1)) > 1e-7,2)],:);
if size(Q,1) < 3, return; end
keep = true(size(Q,1),1);
for i = 2:size(Q,1)-1
    u = Q(i,:) - Q(i-1,:); v = Q(i+1,:) - Q(i,:);
    if abs(u(1)*v(2)-u(2)*v(1)) < 1e-9 && u*v' > 0
        if keepJunction && i == 2, continue; end
        keep(i) = false;
    end
end
Q = Q(keep,:);
end

function n = polyBends(P)
n = 0; if size(P,1) < 3, return; end
d = diff(P,1,1); d = d(any(abs(d) > 1e-9,2),:);
if size(d,1) < 2, return; end
u = d(1:end-1,:); w = d(2:end,:);
n = nnz(abs(u(:,1).*w(:,2)-u(:,2).*w(:,1)) > sum(u.*w,2));
end

function L = polyTravel(P)
if size(P,1) < 2, L = 0; else, L = sum(abs(diff(P,1,1)),'all'); end
end

function tf = scoreLess(a,b)
tf = false;
for i = 1:numel(a)
    if a(i) < b(i) - 1e-9, tf = true; return; end
    if a(i) > b(i) + 1e-9, return; end
end
end

function E = toSeg(P,net)
E = zeros(0,5);
if size(P,1) < 2, return; end
d = diff(P,1,1); k = find(any(abs(d) > 1e-9,2));
if isempty(k), return; end
E = [P(k,:), P(k+1,:), repmat(net,numel(k),1)];
end

function n = countWithScene(P,scene,net)
n = 0;
if isempty(scene) || size(P,1) < 2, return; end
E = toSeg(P,net);
for i = 1:size(E,1)
    a = E(i,1:2); d1 = E(i,3:4)-a;
    for j = 1:size(scene,1)
        if scene(j,5) == net, continue; end
        b = scene(j,1:2); d2 = scene(j,3:4)-b;
        den = d1(1)*d2(2)-d1(2)*d2(1);
        if den == 0, continue; end
        q = b-a;
        u = (q(1)*d2(2)-q(2)*d2(1))/den;
        v = (q(1)*d1(2)-q(2)*d1(1))/den;
        if u > 0.01 && u < 0.99 && v > 0.01 && v < 0.99
            n = n + 1;
        end
    end
end
end

function total = conflictLengthWithScene(P,scene,net,minDist)
total = 0;
if isempty(scene) || size(P,1) < 2, return; end
E = toSeg(P,net);
tol = 0.5;
for i = 1:size(E,1)
    d = E(i,3:4)-E(i,1:2);
    if abs(d(2)) <= tol
        j = find(scene(:,5) ~= net & abs(scene(:,4)-scene(:,2)) <= tol & ...
            abs(scene(:,2)-E(i,2)) < minDist);
        if ~isempty(j)
            lo = max(min(E(i,1),E(i,3)),min(scene(j,1),scene(j,3)));
            hi = min(max(E(i,1),E(i,3)),max(scene(j,1),scene(j,3)));
            ov = hi-lo; total = total + sum(ov(ov > tol));
        end
    elseif abs(d(1)) <= tol
        j = find(scene(:,5) ~= net & abs(scene(:,3)-scene(:,1)) <= tol & ...
            abs(scene(:,1)-E(i,1)) < minDist);
        if ~isempty(j)
            lo = max(min(E(i,2),E(i,4)),min(scene(j,2),scene(j,4)));
            hi = min(max(E(i,2),E(i,4)),max(scene(j,2),scene(j,4)));
            ov = hi-lo; total = total + sum(ov(ov > tol));
        end
    end
end
end

function n = segmentCrossScene(seg,scene,net)
n = 0; if isempty(scene), return; end
a = seg(1:2); d1 = seg(3:4)-a;
for j = 1:size(scene,1)
    if scene(j,5) == net, continue; end
    b = scene(j,1:2); d2 = scene(j,3:4)-b;
    den = d1(1)*d2(2)-d1(2)*d2(1);
    if den == 0, continue; end
    q = b-a;
    u = (q(1)*d2(2)-q(2)*d2(1))/den;
    v = (q(1)*d1(2)-q(2)*d1(1))/den;
    if u > 0.01 && u < 0.99 && v > 0.01 && v < 0.99, n = n+1; end
end
end

function [total,touch] = segmentNearScene(seg,scene,net,minDist)
total = 0; touch = false;
if isempty(scene), return; end
d = seg(3:4)-seg(1:2); tol = 0.5;
if abs(d(2)) <= tol
    j = find(scene(:,5) ~= net & abs(scene(:,4)-scene(:,2)) <= tol & ...
        abs(scene(:,2)-seg(2)) < minDist);
    if ~isempty(j)
        lo = max(min(seg(1),seg(3)),min(scene(j,1),scene(j,3)));
        hi = min(max(seg(1),seg(3)),max(scene(j,1),scene(j,3)));
        ov = hi-lo; total = sum(ov(ov > tol));
    end
elseif abs(d(1)) <= tol
    j = find(scene(:,5) ~= net & abs(scene(:,3)-scene(:,1)) <= tol & ...
        abs(scene(:,1)-seg(1)) < minDist);
    if ~isempty(j)
        lo = max(min(seg(2),seg(4)),min(scene(j,2),scene(j,4)));
        hi = min(max(seg(2),seg(4)),max(scene(j,2),scene(j,4)));
        ov = hi-lo; total = sum(ov(ov > tol));
    end
end
touch = total > tol;
end
