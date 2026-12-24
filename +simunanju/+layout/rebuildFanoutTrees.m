function [changed, note, report] = rebuildFanoutTrees(scope, opts)
%REBUILDFANOUTTREES Re-group fan-out lines into nested orthogonal trunks.
%
%   Simulink stores a branched signal as a tree of line handles. A flat star
%   with four children pays one turn on every arm and is reported as a triple
%   branch. Rebuilding the same source/destination ports as a nested binary
%   comb lets the vertical trunk carry the shared run and leaves only a short
%   straight branch per destination. This routine is purely graphical: every
%   destination port and every signal metadata field is preserved.

arguments
    scope
    opts.MinFanout (1,1) double {mustBeInteger,mustBeGreaterThanOrEqual(opts.MinFanout,2)} = 2
    opts.Margin (1,1) double {mustBeFinite,mustBeNonnegative} = 3
    opts.MinLineDistance (1,1) double {mustBeFinite,mustBePositive} = 5
    opts.CrossingWeight (1,1) double {mustBeFinite,mustBeNonnegative} = 16
    opts.ConflictWeight (1,1) double {mustBeFinite,mustBeNonnegative} = 1
    opts.BendWeight (1,1) double {mustBeFinite,mustBeNonnegative} = 2
    opts.TripleWeight (1,1) double {mustBeFinite,mustBeNonnegative} = 2
    opts.LengthWeight (1,1) double {mustBeFinite,mustBeNonnegative} = 0.01
    opts.MinStub (1,1) double {mustBeFinite,mustBeNonnegative} = 8
    opts.AllowTrade (1,1) logical = false
    opts.IsCancelled = []
end

scope = getfullname(get_param(scope,'Handle'));
changed = 0;
report = struct('trees',0,'rebuilt',0,'beforeBends',0,'afterBends',0, ...
    'beforeTriples',0,'afterTriples',0,'skipped',0);
if ~isempty(opts.IsCancelled) && opts.IsCancelled(), note='已取消'; return; end

blocks = find_system(scope,'SearchDepth',1,'FollowLinks','off', ...
    'LookUnderMasks','all','Type','block');
blocks = blocks(~strcmp(blocks,scope));
rects = zeros(numel(blocks),4);
for k = 1:numel(blocks)
    rects(k,:) = double(get_param(blocks{k},'Position'));
end

roots = get_param(scope,'Lines');
if isempty(roots)
    note = '没有可重建的分支线树';
    return;
end
rootHandles = reshape([roots.Handle],[],1);
if numel(rootHandles) > 160 || numel(blocks) > 320
    note = '图规模超过扇出树重建的精确搜索预算，保留现有走线';
    return;
end
for rr = reshape(rootHandles,1,[])
    if ~ishandle(rr), continue; end
    root = double(rr);
    src = get_param(root,'SrcPortHandle');
    if ~isscalar(src) || src <= 0 || ~startsWith(get_param(src,'Parent'),[scope '/'])
        report.skipped = report.skipped + 1;
        continue;
    end
    rp = double(get_param(root,'Points'));
    if size(rp,1) < 2 || size(rp,2) ~= 2
        report.skipped = report.skipped + 1;
        continue;
    end
    meta = lineMeta(root);
    leaves = inspectFanTree(root,meta,opts.MinFanout);
    if isempty(leaves), report.skipped = report.skipped + 1; continue; end
    report.trees = report.trees + 1;
    if ~all(startsWith(string(leaves.destBlock),string(scope)+"/"))
        report.skipped = report.skipped + 1;
        continue;
    end
    if numel(unique(leaves.dstPort)) ~= numel(leaves.dstPort)
        report.skipped = report.skipped + 1;
        continue;
    end
    if ~isempty(opts.IsCancelled) && opts.IsCancelled(), note='已取消'; return; end
    other = systemSegments(scope,root);
    cur = treeMeasure(root,other,opts.MinLineDistance);
    [plan,best] = bestVerticalPlan(rp,leaves.endpoints,rects,other,opts);
    if isempty(plan)
        report.skipped = report.skipped + 1;
        continue;
    end
    if ~improvesTree(cur,best,opts)
        report.skipped = report.skipped + 1;
        continue;
    end
    if ~validPlan(plan)
        report.skipped = report.skipped + 1;
        continue;
    end
    applyPlan(scope,root,src,meta,plan);
    changed = changed + 1;
    report.rebuilt = report.rebuilt + 1;
    report.beforeBends = report.beforeBends + cur.bends;
    report.afterBends = report.afterBends + best(3);
    report.beforeTriples = report.beforeTriples + cur.triples;
    report.afterTriples = report.afterTriples + best(4);
end
if changed > 0
    note = sprintf('重建 %d 棵扇出线树为嵌套正交干线',changed);
else
    note = '扇出线树已是最优形态；没有可接受的嵌套重建';
end
end

function [plan,best] = bestVerticalPlan(rp,T,rects,other,opts)
plan = [];
best = inf(1,5); bestCost = Inf;
S = rp(1,:); B = rp(end,:); sy = S(2);
if isempty(T) || size(T,1) < opts.MinFanout, return; end
txMin = min(T(:,1));
if txMin <= S(1) + 1, return; end
% Candidate trunk columns: source stub plus every clear gap between blocks.
xpool = [B(1); S(1)+5; S(1)+2];
xpool = [xpool; rects(:,1)-opts.Margin; rects(:,3)+opts.Margin]; %#ok<AGROW>
bounds = sort([rects(:,1); rects(:,3)]);
mids = (bounds(1:end-1)+bounds(2:end))/2;
xpool = [xpool; mids; other(:,1); other(:,3)]; %#ok<AGROW>
xpool = unique(round(xpool));
% Keep a real Simulink port stub between the branching trunk and the
% leftmost receiver. A 1-3 px final segment is absorbed by the editor as a
% detached fragment instead of attaching to the tree.
lo = S(1)+0.5; hi = txMin-opts.MinStub;
xpool = xpool(xpool >= lo & xpool <= hi);
if isempty(xpool), return; end
if numel(xpool) > 48
    anchor = [B(1); S(1)+5; lo; hi; (lo+hi)/2];
    keep = false(size(xpool));
    for a = reshape(anchor,1,[])
        [~,o] = sort(abs(xpool-a));
        keep(o(1:min(8,numel(o)))) = true;
    end
    xpool = xpool(keep);
end
for X = reshape(xpool,1,[])
    if ~isfinite(X) || X < lo || X > hi, continue; end
    C0 = [X sy];
    rootStem = simplifyPoly([S; C0]);
    if size(rootStem,1) < 2 || ~polyClear(rootStem,rects), continue; end
    yLo = min([sy; T(:,2)]); yHi = max([sy; T(:,2)]);
    if yHi-yLo > 1e-9 && ~segClear([X yLo],[X yHi],rects), continue; end
    up = find(T(:,2) < sy-0.25);
    dn = find(T(:,2) > sy+0.25);
    eq = find(abs(T(:,2)-sy) <= 0.25);
    [~,o] = sort(T(up,2),'descend'); up = up(o);
    [~,o] = sort(T(dn,2),'ascend'); dn = dn(o);
    children = {};
    ok = true;
    if ~isempty(up)
        C1 = [X T(up(1),2)];
        [sub,okUp] = verticalNode(X,up,T,rects,other,opts);
        if ~okUp, ok=false; else
            children{end+1} = branchNode([C0;C1],sub); %#ok<AGROW>
        end
    end
    if ok && ~isempty(dn)
        C1 = [X T(dn(1),2)];
        [sub,okDn] = verticalNode(X,dn,T,rects,other,opts);
        if ~okDn, ok=false; else
            children{end+1} = branchNode([C0;C1],sub); %#ok<AGROW>
        end
    end
    if ~ok, continue; end
    for k = reshape(eq,1,[])
        P = bestLeafRoute(C0,T(k,:),rects,other,opts);
        if isempty(P), ok=false; break; end
        children{end+1} = leafNode(P); %#ok<AGROW>
    end
    if ~ok || isempty(children), continue; end
    planNow = struct('rootStem',rootStem,'children',{children},'trunkX',X);
    sc = planMeasure(planNow,other,opts.MinLineDistance);
    cost = planCost(sc,opts);
    if cost < bestCost - 1e-9
        bestCost = cost; best = sc; plan = planNow;
    end
end
end

function [children,ok] = verticalNode(X,ids,T,rects,other,opts)
children = {}; ok = true;
if isempty(ids), return; end
curY = T(ids(1),2);
C = [X curY];
same = ids(abs(T(ids,2)-curY) <= 0.25);
rest = ids(~ismember(ids,same));
for k = reshape(same,1,[])
    P = bestLeafRoute(C,T(k,:),rects,other,opts);
    if isempty(P), ok=false; return; end
    children{end+1} = leafNode(P); %#ok<AGROW>
end
if ~isempty(rest)
    C2 = [X T(rest(1),2)];
    [sub,okSub] = verticalNode(X,rest,T,rects,other,opts);
    if ~okSub, ok=false; return; end
    children{end+1} = branchNode([C;C2],sub); %#ok<AGROW>
end
end

function n = leafNode(P), n=struct('leaf',true,'poly',P); end
function n = branchNode(stem,children)
n=struct('leaf',false,'stem',stem,'children',{children});
end

function P = bestLeafRoute(C,T,rects,other,opts)
% Connect two points on the same row. Prefer a straight run, then the
% shortest obstacle-free detour that adds the fewest crossings/overlaps.
if abs(C(2)-T(2)) > 0.25 || T(1) <= C(1)+1e-9
    P = [];
    return;
end
cands = {};
if polyClear([C;T],rects)
    cands{end+1,1} = simplifyPoly([C;T]);
end
X = C(1); ty = T(2); tx = T(1); m = opts.Margin;
ys = [rects(:,2)-m; rects(:,4)+m; rects(:,2)+m; rects(:,4)-m];
ys = unique(round(ys(:)));
bounds = sort([rects(:,2);rects(:,4)]);
ys = unique([ys; round((bounds(1:end-1)+bounds(2:end))/2)]);
loY = min(rects(:,2))-60; hiY = max(rects(:,4))+60;
ys = ys(ys >= loY & ys <= hiY);
if numel(ys) > 32
    anchor = [ty; ty-15; ty+15; min(rects(:,2))-m; max(rects(:,4))+m];
    keep = false(size(ys));
    for a = reshape(anchor,1,[])
        [~,o] = sort(abs(ys-a));
        keep(o(1:min(5,numel(o)))) = true;
    end
    ys = ys(keep);
end
xs = [rects(:,1)-m; rects(:,3)+m; rects(:,1)+m; rects(:,3)-m];
xs = unique(round(xs(:)));
xs = xs(xs > X+0.5 & xs < tx-0.5);
xrPool = unique([tx; xs]);
for y = reshape(ys,1,[])
    if ~segClear([X ty],[X y],rects), continue; end
    for xr = reshape(xrPool,1,[])
        P = simplifyPoly([C; [X y]; [xr y]; [xr ty]; T]);
        if polyClear(P,rects), cands{end+1,1} = P; end %#ok<AGROW>
    end
end
if isempty(cands), P=[]; return; end
P = []; best = inf(1,5);
for k = 1:numel(cands)
    Q = cands{k};
    if any(Q(1:end-1,1)~=Q(2:end,1) & Q(1:end-1,2)~=Q(2:end,2)), continue; end
    [cr,conf] = segmentsVsScene(Q,other,opts.MinLineDistance);
    sc = [double(conf>0.5), cr, conf, polyBends(Q), polyLength(Q)];
    if lexLess(sc,best), best=sc; P=Q; end
end
end

function applyPlan(scope,root,src,meta,plan)
delete_line(root);
add_line(scope,plan.rootStem);
for k = 1:numel(plan.children)
    applyNode(scope,plan.children{k});
end
nr = get_param(src,'Line');
if nr <= 0
    error('simunanju:layout:FanTree','重建扇出线树后无法定位根信号线。');
end
if ~isempty(meta.Name), set_param(nr,'Name',meta.Name); end
if ~isempty(meta.Tag), set_param(nr,'Tag',meta.Tag); end
if ~isempty(meta.Description), set_param(nr,'Description',meta.Description); end
end

function tf = validPlan(plan)
tf = validPoly(plan.rootStem) && validNodes(plan.children);
end

function tf = validNodes(nodes)
tf = true;
for k = 1:numel(nodes)
    if nodes{k}.leaf
        if ~validPoly(nodes{k}.poly), tf=false; return; end
    else
        if ~validPoly(nodes{k}.stem) || ~validNodes(nodes{k}.children)
            tf=false; return;
        end
    end
end
end

function tf = validPoly(P)
tf = isnumeric(P) && size(P,1) >= 2 && size(P,2) == 2 && ...
    all(isfinite(P),'all') && all(abs(P(:,1)-round(P(:,1)))<1e-6) && ...
    all(abs(P(:,2)-round(P(:,2)))<1e-6);
end

function applyNode(scope,node)
if node.leaf
    add_line(scope,node.poly);
else
    add_line(scope,node.stem);
    for k = 1:numel(node.children)
        applyNode(scope,node.children{k});
    end
end
end

function leaves = inspectFanTree(root,meta,minFanout)
leaves = [];
endp = zeros(0,2); dp = zeros(0,1); db = cell(0,1);
stack = root;
while ~isempty(stack)
    h = stack(1); stack(1) = [];
    if h ~= root
        m = lineMeta(h);
        if ~strcmp(m.Name,meta.Name) || ~strcmp(m.Tag,meta.Tag) || ...
                ~strcmp(m.Description,meta.Description)
            leaves = [];
            return
        end
    end
    ch = get_param(h,'LineChildren'); ch = ch(ch>0);
    d = get_param(h,'DstPortHandle'); d = d(d>0);
    if isempty(ch)
        if numel(d) ~= 1, leaves=[]; return; end
        p = double(get_param(h,'Points'));
        if size(p,1) < 2, leaves=[]; return; end
        endp(end+1,:) = p(end,:); %#ok<AGROW>
        dp(end+1,1) = d(1); %#ok<AGROW>
        db{end+1,1} = get_param(d(1),'Parent'); %#ok<AGROW>
    end
    stack = [stack; ch(:)]; %#ok<AGROW>
end
if numel(dp) < minFanout, leaves=[]; return; end
leaves = struct('endpoints',{endp},'dstPort',{dp},'destBlock',{db});
end

function m = lineMeta(h)
m = struct('Name',get_param(h,'Name'),'Tag',get_param(h,'Tag'), ...
    'Description',get_param(h,'Description'));
end

function [cur,segs,pts] = treeMeasure(root,other,minDist)
cur = struct('crossings',0,'conflict',0,'bends',0,'triples',0,'length',0);
segs = zeros(0,4); pts = {};
stack = root;
while ~isempty(stack)
    h = stack(1); stack(1) = [];
    P = double(get_param(h,'Points'));
    if size(P,1) >= 2
        cur.bends = cur.bends + polyBends(P);
        cur.length = cur.length + polyLength(P);
        segs = [segs; polySegments(P)]; %#ok<AGROW>
        pts{end+1} = P; %#ok<AGROW>
    end
    ch = get_param(h,'LineChildren'); ch = ch(ch>0);
    if numel(ch) >= 3, cur.triples = cur.triples + 1; end
    stack = [stack; ch(:)]; %#ok<AGROW>
end
[cur.crossings,cur.conflict] = rawSegmentsVsScene(segs,other,minDist);
end

function sc = planMeasure(plan,other,minDist)
[bends,triples,segs,len] = scoreNode(plan.rootStem,plan.children);
[cr,conf] = rawSegmentsVsScene(segs,other,minDist);
sc = [cr, conf, bends, triples, len];
end

function [bends,triples,segs,totalLen] = scoreNode(inPoly,children)
segs = polySegments(inPoly); totalLen = polyLength(inPoly);
while numel(children) == 1
    ch = children{1};
    if ch.leaf
        P = mergePoly(inPoly,ch.poly);
        segs = polySegments(P); totalLen = polyLength(P);
        bends = polyBends(P); triples = 0;
        return
    end
    inPoly = mergePoly(inPoly,ch.stem);
    segs = polySegments(inPoly); totalLen = polyLength(inPoly);
    children = ch.children;
end
bends = polyBends(inPoly);
triples = double(numel(children)>=3);
for k = 1:numel(children)
    ch = children{k};
    if ch.leaf
        bends = bends + polyBends(ch.poly);
        totalLen = totalLen + polyLength(ch.poly);
        segs = [segs; polySegments(ch.poly)]; %#ok<AGROW>
    else
        [b,t,s,l] = scoreNode(ch.stem,ch.children);
        bends = bends + b; triples = triples + t;
        totalLen = totalLen + l;
        segs = [segs; s]; %#ok<AGROW>
    end
end
end

function Q = mergePoly(A,B)
if isempty(A), Q=B; return; end
if isempty(B), Q=A; return; end
Q = simplifyPoly([A; B(2:end,:)]);
end

function tf = improvesTree(cur,sc,opts)
% sc = [crossings, conflict, bends, triples, length].
c0 = [cur.crossings,cur.conflict,cur.bends,cur.triples,cur.length];
if opts.AllowTrade
    tf = planCost(sc,opts) < planCost(c0,opts) - 1e-9;
    return
end
if sc(1) > c0(1)+1e-9 || sc(2) > c0(2)+0.5 || ...
        sc(3) > c0(3) || sc(4) > c0(4)
    tf = false; return;
end
tf = sc(1) < c0(1) || sc(2) < c0(2)-0.5 || ...
    sc(3) < c0(3) || sc(4) < c0(4) || sc(5) < c0(5)-0.5;
end

function c = planCost(sc,opts)
c = sc(1)*opts.CrossingWeight + sc(2)*opts.ConflictWeight + ...
    sc(3)*opts.BendWeight + sc(4)*opts.TripleWeight + ...
    sc(5)*opts.LengthWeight;
end

function segs = systemSegments(scope,excludeRoot)
segs = zeros(0,4);
roots = get_param(scope,'Lines');
if isempty(roots), return; end
for h = reshape([roots.Handle],1,[])
    if double(h) == double(excludeRoot), continue; end
    stack = double(h);
    while ~isempty(stack)
        x = stack(1); stack(1) = [];
        P = double(get_param(x,'Points'));
        if size(P,1) >= 2, segs = [segs; polySegments(P)]; end %#ok<AGROW>
        ch = get_param(x,'LineChildren'); ch = ch(ch>0);
        stack = [stack; ch(:)]; %#ok<AGROW>
    end
end
end

function [crossings,conflict] = segmentsVsScene(P,scene,minDist)
if size(P,1) < 2, crossings=0; conflict=0; return; end
segs = polySegments(P);
[crossings,conflict] = rawSegmentsVsScene(segs,scene,minDist);
end

function [crossings,conflict] = rawSegmentsVsScene(segs,scene,minDist)
crossings = 0; conflict = 0; tol = 0.5;
if isempty(segs) || isempty(scene), return; end
for i = 1:size(segs,1)
    a = segs(i,1:2); d1 = segs(i,3:4)-a;
    for j = 1:size(scene,1)
        b = scene(j,1:2); d2 = scene(j,3:4)-b;
        den = d1(1)*d2(2)-d1(2)*d2(1);
        if den ~= 0
            q = b-a;
            u = (q(1)*d2(2)-q(2)*d2(1))/den;
            v = (q(1)*d1(2)-q(2)*d1(1))/den;
            if u > 0.01 && u < 0.99 && v > 0.01 && v < 0.99
                crossings = crossings + 1;
            end
        end
    end
    conflict = conflict + segmentConflict(segs(i,:),scene,minDist,tol);
end
end

function total = segmentConflict(seg,scene,minDist,tol)
total = 0; d = seg(3:4)-seg(1:2);
if abs(d(2)) <= tol
    j = abs(scene(:,4)-scene(:,2)) <= tol & ...
        abs(scene(:,2)-seg(2)) < minDist;
    if any(j)
        lo = max(min(seg(1),seg(3)),min(scene(j,1),scene(j,3)));
        hi = min(max(seg(1),seg(3)),max(scene(j,1),scene(j,3)));
        ov = hi-lo; total = sum(ov(ov>tol));
    end
elseif abs(d(1)) <= tol
    j = abs(scene(:,3)-scene(:,1)) <= tol & ...
        abs(scene(:,1)-seg(1)) < minDist;
    if any(j)
        lo = max(min(seg(2),seg(4)),min(scene(j,2),scene(j,4)));
        hi = min(max(seg(2),seg(4)),max(scene(j,2),scene(j,4)));
        ov = hi-lo; total = sum(ov(ov>tol));
    end
end
end

function segs = polySegments(P)
if size(P,1) < 2, segs=zeros(0,4); return; end
d = diff(P,1,1); keep = find(any(abs(d)>1e-9,2));
segs = [P(keep,:),P(keep+1,:)];
end

function tf = polyClear(P,rects)
tf = true;
for k = 1:size(P,1)-1
    if ~segClear(P(k,:),P(k+1,:),rects), tf=false; return; end
end
end

function tf = segClear(a,b,rects)
tf = true; tol = 0.5;
if abs(a(1)-b(1)) < 1e-9
    x=a(1); lo=min(a(2),b(2)); hi=max(a(2),b(2));
    if hi-lo <= 1e-9, return; end
    if any(rects(:,1)<x-tol & rects(:,3)>x+tol & ...
            rects(:,2)<hi-tol & rects(:,4)>lo+tol), tf=false; end
elseif abs(a(2)-b(2)) < 1e-9
    y=a(2); lo=min(a(1),b(1)); hi=max(a(1),b(1));
    if hi-lo <= 1e-9, return; end
    if any(rects(:,2)<y-tol & rects(:,4)>y+tol & ...
            rects(:,1)<hi-tol & rects(:,3)>lo+tol), tf=false; end
else
    tf = false;
end
end

function P = simplifyPoly(P)
if size(P,1) < 3, return; end
keep = true(size(P,1),1);
for i = 2:size(P,1)-1
    a = P(i,:)-P(i-1,:); b = P(i+1,:)-P(i,:);
    if norm(a) < 1e-9 || norm(b) < 1e-9 || ...
            (abs(a(1)*b(2)-a(2)*b(1)) < 1e-9 && dot(a,b) > 0)
        keep(i) = false;
    end
end
P = P(keep,:);
if size(P,1)==1, P=[P;P]; end
end

function n = polyBends(P)
n = 0;
if size(P,1) < 3, return; end
d = diff(P,1,1);
d = d(any(abs(d)>1e-6,2),:);
for i = 1:size(d,1)-1
    if abs(d(i,1)*d(i+1,2)-d(i,2)*d(i+1,1)) > 1e-6 || dot(d(i,:),d(i+1,:)) < 0
        n = n + 1;
    end
end
end

function L = polyLength(P)
if size(P,1) < 2, L=0; else, L=sum(abs(diff(P,1,1)),'all'); end
end

function tf = lexLess(a,b)
tf = false;
for k = 1:numel(a)
    if a(k) < b(k)-1e-9, tf=true; return; end
    if a(k) > b(k)+1e-9, return; end
end
end
