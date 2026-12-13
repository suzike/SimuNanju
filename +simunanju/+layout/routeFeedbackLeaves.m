function report = routeFeedbackLeaves(scope, opts)
%ROUTEFEEDBACKLEAVES Route return SEGMENTS below the diagram, trunk untouched.
%   The automatic pass (routeFeedbackLanes) only touches a tree whose every
%   destination is left of its driver. Many real loops also drive an outport, so
%   the return child must move while the forward part of the same net stays.
%   This explicit pass does exactly that: a LEAF segment (no children) whose
%   destination lies left of the whole tree's driver is re-routed through a lane
%   below all blocks. Trunks, forward children, block positions, names and line
%   parameters are untouched - only that segment's Points change.
%
%   Kept separate from the automatic pass on purpose: moving more segments in
%   every candidate raised crossings on the frozen models (climate 9 -> 28).
%
%   report.changed  number of return segments re-routed
%   report.reverted number restored because the lane hit a block
%   report.nets     number of line trees that contained such a segment
arguments
    scope
    opts.LaneGap (1,1) double {mustBeFinite,mustBePositive} = 18
    opts.NetPitch (1,1) double {mustBeFinite,mustBePositive} = 14
    opts.Stub (1,1) double {mustBeFinite,mustBePositive} = 12
end

report = struct('changed',0,'reverted',0,'nets',0);
blocks = find_system(scope,'SearchDepth',1,'FindAll','on','LookUnderMasks','all', ...
    'FollowLinks','on','Type','block');
blocks = blocks(:); blocks(blocks == get_param(scope,'Handle')) = [];
if isempty(blocks), return; end
P = get_param(blocks,'Position');
if iscell(P), pos = cell2mat(P); else, pos = reshape(double(P),1,4); end
pos = pos(:,1:4);
bottom = max(pos(:,4)); right = max(pos(:,3));
ls = find_system(scope,'SearchDepth',1,'FindAll','on','LookUnderMasks','all', ...
    'FollowLinks','off','Type','line');
if isempty(ls), return; end
ls = ls(:);
parents = arrayfun(@(l) get_param(l,'LineParent'), ls);
roots = ls(parents == -1);
if isempty(roots), return; end

lane = 0;
for r = 1:numel(roots)
    root = roots(r);
    sp0 = get_param(root,'SrcPortHandle');
    if isscalar(sp0) && sp0 > 0
        q0 = double(get_param(sp0,'Position')); rootX = q0(1);
    else
        rootX = -inf;
    end
    segs = treeSegments(root);
    counted = false;
    for s = reshape(segs,1,[])
        ch = get_param(s,'LineChildren'); ch = ch(ch > 0);
        if ~isempty(ch), continue; end
        dp = get_param(s,'DstPortHandle');
        if ~isscalar(dp) || dp <= 0, continue; end
        if any(get_param(s,'SrcPortHandle') <= 0), continue; end
        q = double(get_param(s,'Points'));
        if size(q,1) < 2, continue; end
        d = double(get_param(dp,'Position'));
        if d(1) >= rootX - 1, continue; end
        if ~counted, report.nets = report.nets + 1; counted = true; end
        lane = lane + 1;
        laneY = bottom + opts.LaneGap + (lane-1)*opts.NetPitch;
        if applyLeaf(s,q,d,laneY,pos,right,opts.Stub) && ~treeHitsBlocks(root,pos)
            report.changed = report.changed + 1;
        else
            set_param(s,'Points',q);
            report.reverted = report.reverted + 1;
            lane = lane - 1;
        end
    end
end
end

function segs = treeSegments(root)
segs = zeros(0,1); stack = root;
while ~isempty(stack)
    h = stack(1); stack(1) = [];
    segs(end+1,1) = h; %#ok<AGROW>
    ch = get_param(h,'LineChildren'); ch = ch(ch > 0);
    stack = [stack; ch(:)]; %#ok<AGROW>
end
end

function ok = applyLeaf(s, q, d, laneY, pos, right, stub)
% Junction -> clear right channel -> lane -> the segment's own port stub.
% The last vertex stays the ORIGINAL end: in R2023b an input pin Position is an
% approach point, not the line tip, and rebuilding it bends the stub.
junction = q(1,:); tip = q(end,:);
if size(q,1) >= 2, v = q(end-1,:); else, v = tip; end
x1 = clearChannel(junction(1), junction(2), laneY, pos, right, stub);
if isempty(x1), ok = false; return; end
if abs(v(1)-tip(1)) <= 1e-9 && abs(v(2)-tip(2)) > 1e-9          % vertical stub
    p = simplify([junction; x1 junction(2); x1 laneY; tip(1) laneY; v; tip]);
elseif abs(v(2)-tip(2)) <= 1e-9 && abs(v(1)-tip(1)) > 1e-9      % horizontal stub
    x2 = clearChannelLeft(min(v(1),tip(1)), v(2), laneY, pos, stub);
    if isempty(x2), ok = false; return; end
    p = simplify([junction; x1 junction(2); x1 laneY; x2 laneY; x2 v(2); v; tip]);
else
    x2 = clearChannelLeft(min(d(1),tip(1)), tip(2), laneY, pos, stub);
    if isempty(x2), ok = false; return; end
    p = simplify([junction; x1 junction(2); x1 laneY; x2 laneY; x2 tip(2); tip]);
end
if size(p,1) < 2, ok = false; return; end
set_param(s,'Points',p);
q2 = double(get_param(s,'Points'));
ok = isequal(q2(1,:),junction) && isequal(q2(end,:),tip);
end

function p = simplify(p)
p = p([true; any(diff(p,1,1) ~= 0,2)],:);
end

function x = clearChannel(startX, yTop, yBot, pos, right, stub)
cand = unique([startX; pos(:,3) + stub; right + stub]);
cand = cand(cand >= startX - 1e-6); cand = sort(cand);
lo = min(yTop,yBot); hi = max(yTop,yBot);
for k = 1:numel(cand)
    x = cand(k);
    hit = pos(:,1) < x & pos(:,3) > x & pos(:,2) < hi & pos(:,4) > lo;
    if ~any(hit), return; end
end
x = [];
end

function x = clearChannelLeft(dstX, yTop, yBot, pos, stub)
cand = unique([dstX - stub; pos(:,1) - stub]);
cand = cand(cand <= dstX + 1e-6); cand = sort(cand,'descend');
lo = min(yTop,yBot); hi = max(yTop,yBot);
for k = 1:numel(cand)
    x = cand(k);
    hit = pos(:,1) < x & pos(:,3) > x & pos(:,2) < hi & pos(:,4) > lo;
    if ~any(hit), return; end
end
x = [];
end

function tf = treeHitsBlocks(root, pos)
tf = false; stack = root;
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
                    t1 = (lower - p(s,:))./d(s,:); t2 = (upper - p(s,:))./d(s,:);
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
