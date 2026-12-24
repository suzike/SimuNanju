function [changed,note,report] = compactOuterLanes(scope,isCancelled)
%COMPACTOUTERLANES Pull free outer orthogonal detours inward.
%   This operates only on unbranched line trees in a disposable preview
%   copy. A move must preserve every hard defect, crossing, bend, near-line
%   length, feedback count, and line-tree endpoint while strictly reducing
%   the measured layout width or height. Branch trees are left untouched
%   because their shared junction points can be owned by multiple handles.

arguments
    scope
    isCancelled = []
end

changed = false;
note = '没有可安全内收的外侧正交走线。';
report = struct('box', zeros(1,4), 'candidates', 0, ...
    'before', [], 'after', [], 'acceptedMoves', 0, ...
    'trialLog', strings(0,1), 'candidateGeometry', struct([]));
if ~isempty(isCancelled) && isCancelled()
    note = '已取消';
    return
end

[q0,d] = simunanju.metrics.layoutMetrics(scope);
report.before = q0;
if q0.numBlocks > 80 || q0.numSignalLines > 200
    report.after = q0;
    note = '图规模超出外侧走线内收预算；保留当前布局。';
    return
end
blocks = directBlocks(scope);
if isempty(blocks) || isempty(d.lines)
    return
end
pos = blockPositions(blocks);
box = [min(pos(:,1)), min(pos(:,2)), max(pos(:,3)), max(pos(:,4))];
report.box = box;
initialPoints = d.points;
minStub = 5;
tol = 1e-6;
maxMoves = 4;
changedLines = zeros(0,1);
initialQ = q0;
acceptedMoves = 0;

for move = 1:maxMoves
    if ~isempty(isCancelled) && isCancelled()
        restorePoints(d.lines, initialPoints, changedLines);
        changed = false;
        note = '已取消';
        return
    end
    cands = outerCandidates(d, box, minStub, tol);
    if move == 1
        report.candidates = numel(cands);
        report.candidateGeometry = cands;
    end
    if isempty(cands)
        break
    end
    [accepted, dNext, qNext, linesTouched, log] = tryBestGroup( ...
        scope, q0, d, cands, isCancelled, tol, pos, minStub);
    report.trialLog = [report.trialLog; log]; %#ok<AGROW>
    if ~accepted
        break
    end
    changed = true;
    changedLines = unique([changedLines; linesTouched(:)]); %#ok<AGROW>
    d = dNext;
    q0 = qNext;
    acceptedMoves = acceptedMoves + 1;
end

if changed
    note = sprintf( ...
        '外侧走线内收 %d 处：宽 %.0f→%.0f，高 %.0f→%.0f，线长 %.0f→%.0f。', ...
        acceptedMoves, initialQ.layoutWidth, q0.layoutWidth, ...
        initialQ.layoutHeight, q0.layoutHeight, ...
        initialQ.totalLineLength, q0.totalLineLength);
end
report.after = q0;
report.acceptedMoves = acceptedMoves;
end

function [accepted,nextD,nextQ,touched,log] = tryBestGroup( ...
    scope, q0, d, cands, isCancelled, tol, pos, minStub)
accepted = false;
nextD = d;
nextQ = q0;
touched = zeros(0,1);
log = strings(0,1);
sides = ["left", "right", "top", "bottom"];
for side = sides
    group = cands(string({cands.side}) == string(side));
    if isempty(group)
        continue
    end
    if side == "left" || side == "top"
        extreme = min([group.coord]);
    else
        extreme = max([group.coord]);
    end
    group = group(abs([group.coord] - extreme) <= tol);
    maxDelta = floor(min([group.maxDelta]));
    if maxDelta < 1
        continue
    end
    count = min(maxDelta, 5);
    deltas = unique(round(linspace(maxDelta, 1, count)));
    deltas = sort(deltas, 'descend');
    for delta = deltas
        if ~isempty(isCancelled) && isCancelled()
            return
        end
        [ok, trialD, trialQ, affected, why] = evaluateShift( ...
            scope, q0, d, group, side, delta, tol, pos, minStub);
        log(end+1,1) = sprintf('%s/%s delta=%g: %s', ...
            side, mat2str([group.lineIdx]), delta, why); %#ok<AGROW>
        if ok
            accepted = true;
            nextD = trialD;
            nextQ = trialQ;
            touched = affected;
            return
        end
    end
end
end

function [ok,trialD,trialQ,affected,why] = evaluateShift( ...
    scope, q0, d, group, side, delta, tol, pos, minStub)
ok = false;
why = '';
trialD = d;
trialQ = q0;
affected = unique([group.lineIdx]);
proposed = d.points;
axis = group(1).axis;
sign = 1;
if any(side == ["right", "bottom"])
    sign = -1;
end
for k = 1:numel(group)
    idx = group(k).lineIdx;
    p = proposed{idx};
    rows = group(k).range(1):group(k).range(2);
    p(rows, axis) = p(rows, axis) + sign * delta;
    proposed{idx} = p;
end
for k = reshape(affected, 1, [])
    set_param(d.lines(k), 'Points', proposed{k});
end
for k = reshape(affected, 1, [])
    actual = double(get_param(d.lines(k), 'Points'));
    before = double(d.points{k});
    if isempty(actual) || size(actual, 2) ~= 2 || ...
            norm(actual(1,:) - before(1,:), inf) > tol || ...
            norm(actual(end,:) - before(end,:), inf) > tol
        restorePoints(d.lines, d.points, affected);
        why = 'endpoint changed';
        return
    end
end
if ~segmentsClear(d.lines, affected, pos, minStub, tol)
    restorePoints(d.lines, d.points, affected);
    why = 'block clearance below minimum stub';
    return
end
[q1, d1] = simunanju.metrics.layoutMetrics(scope);
safe = q1.numBlockOverlaps <= q0.numBlockOverlaps && ...
    q1.numLinesCrossingBlocks <= q0.numLinesCrossingBlocks && ...
    q1.numNonOrthogonalSegments <= q0.numNonOrthogonalSegments && ...
    q1.numCrossings <= q0.numCrossings && ...
    q1.numBends <= q0.numBends && ...
    q1.numTripleBranchings <= q0.numTripleBranchings && ...
    q1.numSignalLines == q0.numSignalLines && ...
    q1.numBranchPoints == q0.numBranchPoints && ...
    q1.totalTooSmallLineLineDistance <= ...
        q0.totalTooSmallLineLineDistance + 32 * eps(max([1, q0.totalTooSmallLineLineDistance]));
safe = safe && feedbackNoWorse(q0.numSelfCrossingFeedbackLoops, ...
    q1.numSelfCrossingFeedbackLoops);
strict = q1.layoutWidth < q0.layoutWidth - tol || ...
    q1.layoutHeight < q0.layoutHeight - tol;
compact = q1.layoutArea <= q0.layoutArea + 32 * eps(max([1, q0.layoutArea])) && ...
    q1.totalLineLength <= q0.totalLineLength + ...
        32 * eps(max([1, q0.totalLineLength]));
if safe && strict && compact
    trialD = d1;
    trialQ = q1;
    ok = true;
    why = 'accepted';
else
    restorePoints(d.lines, d.points, affected);
    why = sprintf('safe=%d strict=%d compact=%d w=%g h=%g x=%g b=%g near=%g len=%g', ...
        safe, strict, compact, q1.layoutWidth, q1.layoutHeight, ...
        q1.numCrossings, q1.numBends, q1.totalTooSmallLineLineDistance, ...
        q1.totalLineLength);
end
end

function tf = segmentsClear(lines, affected, pos, clearance, tol)
tf = true;
for k = reshape(affected, 1, [])
    p = double(get_param(lines(k), 'Points'));
    if size(p, 1) < 2
        continue
    end
    for i = 1:size(p, 1) - 1
        a = p(i, :);
        b = p(i + 1, :);
        if norm(a - b, inf) <= tol
            continue
        end
        sx = [min(a(1), b(1)), max(a(1), b(1))];
        sy = [min(a(2), b(2)), max(a(2), b(2))];
        if any(sx(1) < pos(:,3) + clearance - tol & ...
                sx(2) > pos(:,1) - clearance + tol & ...
                sy(1) < pos(:,4) + clearance - tol & ...
                sy(2) > pos(:,2) - clearance + tol)
            tf = false;
            return
        end
    end
end
end

function tf = feedbackNoWorse(before, after)
if ~isfinite(before)
    tf = ~isfinite(after) || after >= 0;
    return
end
tf = isfinite(after) && after <= before;
end

function cands = outerCandidates(d, box, minStub, tol)
cands = struct('lineIdx', {}, 'range', {}, 'axis', {}, 'side', {}, ...
    'coord', {}, 'maxDelta', {});
tree = d.tree;
for idx = 1:numel(d.lines)
    if nnz(tree == tree(idx)) ~= 1
        continue
    end
    p = double(d.points{idx});
    if size(p, 2) ~= 2 || size(p, 1) < 3
        continue
    end
    for axis = 1:2
        runs = axisRuns(p, axis, tol);
        for k = 1:size(runs, 1)
            r = runs(k, :);
            c = p(r(1), axis);
            prev = p(r(1) - 1, axis);
            nxt = p(r(2) + 1, axis);
            if (prev - c) * (nxt - c) <= tol
                continue
            end
            maxDelta = min(abs(prev - c), abs(nxt - c)) - minStub;
            if maxDelta < 1
                continue
            end
            side = "";
            if axis == 1
                if prev > c && nxt > c && c < box(1) - tol
                    side = "left";
                elseif prev < c && nxt < c && c > box(3) + tol
                    side = "right";
                end
            else
                if prev > c && nxt > c && c < box(2) - tol
                    side = "top";
                elseif prev < c && nxt < c && c > box(4) + tol
                    side = "bottom";
                end
            end
            if side == ""
                continue
            end
            edgeDelta = 0;
            if side == "left"
                edgeDelta = box(1) - minStub - c;
            elseif side == "right"
                edgeDelta = c - (box(3) + minStub);
            elseif side == "top"
                edgeDelta = box(2) - minStub - c;
            else
                edgeDelta = c - (box(4) + minStub);
            end
            maxDelta = min(maxDelta, floor(edgeDelta));
            if maxDelta < 1
                continue
            end
            cands(end+1) = struct('lineIdx', idx, 'range', r, 'axis', axis, ...
                'side', side, 'coord', c, 'maxDelta', maxDelta); %#ok<AGROW>
        end
    end
end
end

function runs = axisRuns(p, axis, tol)
runs = zeros(0, 2);
n = size(p, 1);
i = 1;
while i <= n
    j = i;
    while j < n && abs(p(j + 1, axis) - p(i, axis)) <= tol
        j = j + 1;
    end
    if j > i && i > 1 && j < n
        other = p(i:j, 3 - axis);
        if any(abs(diff(other)) > tol)
            runs(end+1, :) = [i, j]; %#ok<AGROW>
        end
    end
    i = j + 1;
end
end

function blocks = directBlocks(scope)
blocks = find_system(scope, 'SearchDepth', 1, 'FindAll', 'on', ...
    'LookUnderMasks', 'all', 'FollowLinks', 'on', 'IncludeCommented', 'on', ...
    'Type', 'block');
blocks = blocks(:);
if isempty(blocks)
    return
end
scopeHandle = get_param(scope, 'Handle');
blocks = blocks(blocks ~= scopeHandle);
end

function pos = blockPositions(blocks)
pos = zeros(numel(blocks), 4);
for k = 1:numel(blocks)
    pos(k, :) = double(get_param(blocks(k), 'Position'));
end
end

function restorePoints(lines, points, affected)
for k = reshape(affected, 1, [])
    if ishandle(lines(k))
        set_param(lines(k), 'Points', points{k});
    end
end
end
