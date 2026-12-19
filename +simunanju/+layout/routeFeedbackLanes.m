function report = routeFeedbackLanes(scope, opts)
%ROUTEFEEDBACKLANES Route right-to-left nets in a dedicated lane below the diagram.
%   Simulink's auto-router draws feedback lines through the middle of the
%   diagram, where they cross every forward run. On slrgex_fuelsys two such
%   nets account for most of the 19 crossings against a human layout of 0.
%   This pass moves each feedback net into its own horizontal lane below all
%   blocks, entering and leaving through a verified clear vertical channel.
%   Forward nets are untouched. Topology, names and line parameters are not
%   changed - only Points.
%
%   report.changed  number of nets re-routed
%   report.reverted number of nets restored because the lane made metrics worse

arguments
    scope
    opts.LaneGap (1,1) double {mustBeFinite,mustBePositive} = 18
    opts.NetPitch (1,1) double {mustBeFinite,mustBePositive} = 14
    opts.Stub (1,1) double {mustBeFinite,mustBePositive} = 12
end

report = struct('changed',0,'reverted',0,'nets',0,'top',0, ...
    'left',0,'right',0,'candidates',0,'reason','');
blocks = find_system(scope,'SearchDepth',1,'FindAll','on','LookUnderMasks','all', ...
    'FollowLinks','on','Type','block');
blocks = blocks(:); blocks(blocks == get_param(scope,'Handle')) = [];
if isempty(blocks), return; end
% get_param returns a NUMERIC row for a single block, not a cell; cell2mat on
% that raises a curly-brace error instead of a useful message.
P = get_param(blocks,'Position');
if iscell(P), pos = cell2mat(P); else, pos = reshape(double(P),1,4); end
pos = pos(:,1:4);
bottom = max(pos(:,4));
top = min(pos(:,2));
right = max(pos(:,3));

ls = find_system(scope,'SearchDepth',1,'FindAll','on','LookUnderMasks','all', ...
    'FollowLinks','off','Type','line');
if isempty(ls), return; end
ls = ls(:);
parents = arrayfun(@(l) get_param(l,'LineParent'), ls);
roots = ls(parents == -1);
if isempty(roots), return; end

lane = 0;
for r = 1:numel(roots)
    h = roots(r);
    sp = get_param(h,'SrcPortHandle');
    if isempty(sp) || sp == -1, continue; end
    srcPt = double(get_param(sp,'Position'));
    dsts = collectDests(h);
    if isempty(dsts), continue; end
    % Feedback = every destination port sits left of the source port.
    if ~all(dsts(:,1) < srcPt(1) - 1), continue; end
    report.nets = report.nets + 1; lane = lane + 1;
    old = snapshotTree(h);
    base=safeMetrics(scope); bestMode=0; bestKey=sceneKey(base,0);
    modes=[0 1 2 3 4];
    for mode=modes
        restoreTree(old);
        if mode==0
            ok=true;
        elseif mode==1
            ok=applyLane(h,srcPt,dsts,bottom+opts.LaneGap+(lane-1)*opts.NetPitch,pos,right,opts.Stub);
        elseif mode==2
            ok=applyLane(h,srcPt,dsts,top-opts.LaneGap-(lane-1)*opts.NetPitch,pos,right,opts.Stub);
        elseif mode==3
            ok=applySideLane(h,srcPt,dsts,min(pos(:,1))-opts.LaneGap-(lane-1)*opts.NetPitch,true);
        else
            ok=applySideLane(h,srcPt,dsts,max(pos(:,3))+opts.LaneGap+(lane-1)*opts.NetPitch,false);
        end
        report.candidates=report.candidates+1;
        if ~ok || treeHitsBlocks(h,pos), continue; end
        candidate=safeMetrics(scope);
        if ~candidateAllowed(base,candidate), continue; end
        key=sceneKey(candidate,mode);
        if lexLess(key,bestKey), bestMode=mode; bestKey=key; end
    end
    restoreTree(old);
    if bestMode==0, report.reverted=report.reverted+1; continue; end
    if bestMode==1
        ok=applyLane(h,srcPt,dsts,bottom+opts.LaneGap+(lane-1)*opts.NetPitch,pos,right,opts.Stub);
    elseif bestMode==2
        ok=applyLane(h,srcPt,dsts,top-opts.LaneGap-(lane-1)*opts.NetPitch,pos,right,opts.Stub);
        report.top=report.top+ok;
    elseif bestMode==3
        ok=applySideLane(h,srcPt,dsts,min(pos(:,1))-opts.LaneGap-(lane-1)*opts.NetPitch,true);
        report.left=report.left+ok;
    else
        ok=applySideLane(h,srcPt,dsts,max(pos(:,3))+opts.LaneGap+(lane-1)*opts.NetPitch,false);
        report.right=report.right+ok;
    end
    if ok && ~treeHitsBlocks(h,pos), report.changed=report.changed+1; else, restoreTree(old); report.reverted=report.reverted+1; end
end
report.reason=sprintf('全局反馈通道候选 %d 个，采用 %d 条。',report.candidates,report.changed);
end

function q=safeMetrics(scope), q=simunanju.metrics.layoutMetrics(scope); end
function tf=candidateAllowed(a,b)
tf=b.numBlockOverlaps<=a.numBlockOverlaps && b.numLinesCrossingBlocks<=a.numLinesCrossingBlocks && ...
    b.numNonOrthogonalSegments<=a.numNonOrthogonalSegments && b.numCrossings<=a.numCrossings && ...
    b.numSelfCrossingFeedbackLoops<=a.numSelfCrossingFeedbackLoops && ...
    b.totalTooSmallLineLineDistance<=a.totalTooSmallLineLineDistance+32*eps(max([1 a.totalTooSmallLineLineDistance b.totalTooSmallLineLineDistance]));
end
function k=sceneKey(q,mode), k=[q.numSelfCrossingFeedbackLoops q.numCrossings q.numLinesCrossingBlocks q.numNonOrthogonalSegments q.totalTooSmallLineLineDistance q.numBends q.totalLineLength q.layoutArea q.aspectRatio mode]; end
function tf=lexLess(a,b), i=find(a~=b,1); tf=~isempty(i)&&a(i)<b(i); end
function ok=applySideLane(root,srcPt,dsts,x,left)
ok=false; if isempty(dsts),return;end; if left&&x>=srcPt(1)||~left&&x<=srcPt(1),return;end
kids=get_param(root,'LineChildren');kids=kids(kids>0); if numel(kids)<size(dsts,1)-1,return;end
[~,o]=sort(dsts(:,2));dsts=dsts(o,:); set_param(root,'Points',compactPoints([srcPt;x srcPt(2);x dsts(1,2);dsts(1,:)]));
for i=2:size(dsts,1),set_param(kids(i-1),'Points',compactPoints([x dsts(i,2);dsts(i,:)]));end;ok=true;
end
function p=compactPoints(p),p=p([true;any(diff(p,1,1)~=0,2)],:);end

function dsts = collectDests(root)
% All destination port positions of one line tree.
dsts = zeros(0,2);
stack = root;
while ~isempty(stack)
    h = stack(1); stack(1) = [];
    dp = get_param(h,'DstPortHandle');
    for k = 1:numel(dp)
        if dp(k) ~= -1
            dsts(end+1,:) = get_param(dp(k),'Position'); %#ok<AGROW>
        end
    end
    ch = get_param(h,'LineChildren');
    ch = ch(ch > 0);
    stack = [stack; ch(:)]; %#ok<AGROW>
end
end

function ok = applyLane(root, srcPt, dsts, laneY, pos, right, stub)
% Trunk: source -> clear vertical channel -> lane -> leftmost destination.
% Each destination branches up from the lane at its own clear channel.
ok = false;
exitX = clearChannel(srcPt(1), srcPt(2), laneY, pos, right, stub);
if isempty(exitX), return; end
[~, ord] = sort(dsts(:,1), 'descend');   % root takes the rightmost dest
dsts = dsts(ord,:);
entryX = zeros(size(dsts,1),1);
for k = 1:size(dsts,1)
    entryX(k) = clearChannelLeft(dsts(k,1), dsts(k,2), laneY, pos, stub);
    if isempty(entryX(k)), return; end
end
trunkLeft = min(entryX);
trunk = [srcPt; exitX, srcPt(2); exitX, laneY; trunkLeft, laneY];
children = get_param(root,'LineChildren');
children = children(children > 0);
% Root reaches the first destination; the rest branch off the lane.
p0 = [trunk; entryX(1), laneY; entryX(1), dsts(1,2); dsts(1,:)];
set_param(root,'Points',p0);
for k = 2:size(dsts,1)
    if k-1 > numel(children), return; end
    pk = [entryX(k), laneY; entryX(k), dsts(k,2); dsts(k,:)];
    set_param(children(k-1),'Points',pk);
end
% Any deeper children are left to the auto-router on the new trunk.
if numel(children) > size(dsts,1)-1
    deeper = children(size(dsts,1):end);
    Simulink.BlockDiagram.routeLine(deeper);
end
ok = true;
end

function x = clearChannel(startX, yTop, yBot, pos, right, stub)
% Smallest x >= startX whose vertical span [yTop,yBot] misses every block.
cand = unique([startX; pos(:,3) + stub; right + stub]);
cand = cand(cand >= startX - 1e-6);
cand = sort(cand);
lo = min(yTop,yBot); hi = max(yTop,yBot);
for k = 1:numel(cand)
    x = cand(k);
    hit = pos(:,1) < x & pos(:,3) > x & pos(:,2) < hi & pos(:,4) > lo;
    if ~any(hit), return; end
end
x = [];
end

function x = clearChannelLeft(dstX, yTop, yBot, pos, stub)
% Largest x <= dstX whose vertical span misses every block (approach from left).
cand = unique([dstX - stub; pos(:,1) - stub]);
cand = cand(cand <= dstX + 1e-6);
cand = sort(cand, 'descend');
lo = min(yTop,yBot); hi = max(yTop,yBot);
for k = 1:numel(cand)
    x = cand(k);
    hit = pos(:,1) < x & pos(:,3) > x & pos(:,2) < hi & pos(:,4) > lo;
    if ~any(hit), return; end
end
x = [];
end

function tf = treeHitsBlocks(root, pos)
tf = false;
stack = root;
while ~isempty(stack)
    h = stack(1); stack(1) = [];
    p = get_param(h,'Points');
    if size(p,1) >= 2
        d = diff(p,1,1);
        for b = 1:size(pos,1)
            lower = pos(b,1:2)+0.5; upper = pos(b,3:4)-0.5;
            if any(lower >= upper), continue; end
            for s = 1:size(d,1)
                if d(s,1) == 0 || d(s,2) == 0
                    lo = min(p(s,:),p(s+1,:)); hi = max(p(s,:),p(s+1,:));
                    if all(hi > lower & lo < upper), tf = true; return; end
                else
                    t1 = (lower - p(s,:))./d(s,:);
                    t2 = (upper - p(s,:))./d(s,:);
                    en = max(0,max(min(t1,t2))); lv = min(1,min(max(t1,t2)));
                    if en < lv, tf = true; return; end
                end
            end
        end
    end
    ch = get_param(h,'LineChildren'); ch = ch(ch > 0);
    stack = [stack; ch(:)]; %#ok<AGROW>
end
end

function snap = snapshotTree(root)
snap = struct('h',{},'pts',{});
stack = root;
while ~isempty(stack)
    h = stack(1); stack(1) = [];
    snap(end+1) = struct('h',h,'pts',get_param(h,'Points')); %#ok<AGROW>
    ch = get_param(h,'LineChildren'); ch = ch(ch > 0);
    stack = [stack; ch(:)]; %#ok<AGROW>
end
end

function restoreTree(snap)
for k = 1:numel(snap)
    if ishandle(snap(k).h)
        set_param(snap(k).h,'Points',snap(k).pts);
    end
end
end

function n = treeCrossings(scope, root) %#ok<DEFNU>
% Proper intersections between this tree and every other net in the scope.
% Used as a do-no-harm test for feedback lanes; NaN when the pair count would
% be too large to measure cheaply.
n = NaN;
mine = treeHandles(root);
ls = find_system(scope,'SearchDepth',1,'FindAll','on','LookUnderMasks','all', ...
    'FollowLinks','off','Type','line');
others = setdiff(ls(:),mine);
A = segmentsOf(mine); B = segmentsOf(others);
if isempty(A) || isempty(B), n = 0; return; end
if size(A,1)*size(B,1) > 2e6, return; end
n = 0;
for i = 1:size(A,1)
    a = A(i,1:2); d1 = A(i,3:4)-a;
    lo = min(A(i,1:2),A(i,3:4)); hi = max(A(i,1:2),A(i,3:4));
    j = find(max(B(:,1),B(:,3)) >= lo(1) & min(B(:,1),B(:,3)) <= hi(1) & ...
             max(B(:,2),B(:,4)) >= lo(2) & min(B(:,2),B(:,4)) <= hi(2));
    for k = reshape(j,1,[])
        b = B(k,1:2); d2 = B(k,3:4)-b;
        den = d1(1)*d2(2)-d1(2)*d2(1);
        if den == 0, continue; end
        q = b-a;
        u = (q(1)*d2(2)-q(2)*d2(1))/den;
        v = (q(1)*d1(2)-q(2)*d1(1))/den;
        if u > 0.01 && u < 0.99 && v > 0.01 && v < 0.99, n = n + 1; end
    end
end
end

function hs = treeHandles(root)
hs = zeros(0,1); stack = root;
while ~isempty(stack)
    h = stack(1); stack(1) = [];
    hs(end+1,1) = h; %#ok<AGROW>
    ch = get_param(h,'LineChildren'); ch = ch(ch > 0);
    stack = [stack; ch(:)]; %#ok<AGROW>
end
end

function S = segmentsOf(handles)
S = zeros(0,4);
for k = 1:numel(handles)
    p = double(get_param(handles(k),'Points'));
    if size(p,1) < 2, continue; end
    d = diff(p,1,1); keep = find(any(d ~= 0,2));
    if isempty(keep), continue; end
    S = [S; p(keep,:), p(keep+1,:)]; %#ok<AGROW>
end
end
