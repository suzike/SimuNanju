function movePortBlocksExact(ctx, blocks, target)
%MOVEPORTBLOCKSEXACT Move both sides of an interface as ONE undoable command.
%   blocks: distinct direct-child Inport/Outport handles. target: N-by-4
%   integer Position rectangles, in the same order. Only translations are
%   supported. No writes/history on DryRun or an empty move. No router, line
%   reconstruction, global grid settings, or model-wide snapshot.
if ctx.DryRun, return; end
blocks = blocks(:);
if ~isnumeric(target) || ~isreal(target) || ~isequal(size(target),[numel(blocks) 4]) || ...
        any(~isfinite(target(:))) || any(target(:) ~= fix(target(:))) || numel(unique(blocks)) ~= numel(blocks)
    error('simunanju:portMove:Plan','Expected distinct blocks and one integer rectangle per block.');
end
positions = zeros(numel(blocks),4);
for k = 1:numel(blocks), positions(k,:) = get_param(blocks(k),'Position'); end
if ~isequal(target(:,3:4)-target(:,1:2), positions(:,3:4)-positions(:,1:2))
    error('simunanju:portMove:Plan','Port arrangement cannot resize blocks.');
end
moving = any(positions ~= target,2);
blocks = blocks(moving); target = target(moving,:);
if isempty(blocks), return; end
sys = get_param(char(ctx.SystemPath),'Handle');
before = simunanju.ops.readPortMoveGeometry(sys,blocks);  % preflight ALL trees
if ~isequal(before.positions,positions(moving,:))
    error('simunanju:portMove:Conflict','Port positions changed during planning.');
end
applyOrder = 1:numel(blocks);
undoOrder = fliplr(applyOrder);
after = transition(sys,blocks,before,target,[],applyOrder);
try
    ctx.push("移动端口块及连线", ...
        @() transition(sys,blocks,after,before.positions,before,undoOrder), ...
        @() transition(sys,blocks,before,after.positions,after,applyOrder));
catch ME
    try
        transition(sys,blocks,after,before.positions,before,undoOrder);  % not registered yet
    catch rollbackError
        ME = addCause(ME,rollbackError);
    end
    rethrow(ME);
end
end

function result = transition(sys,blocks,source,pos,goal,order)
% Check BEFORE writes, including empty pins, both ends of each signal,
% peer pin positions and exact (not compacted) Points. Line handles may
% legitimately change between history steps; they are not the identity.
current = simunanju.ops.readPortMoveGeometry(sys,blocks);
if ~isequal(current,source)
    error('simunanju:portMove:Conflict', ...
        'Port positions, pins or incident signals changed outside this command. Nothing was written.');
end
fixed = repelem(~ismember(source.ends,source.pins),1,2);
attempted = 0;
try
    for i = 1:numel(order)
        k = order(i); attempted = i;     % even a throwing setter may have taken effect
        set_param(blocks(k),'Position',pos(k,:));
    end
    if isempty(goal)                    % observe the initial route; never re-route it
        result = simunanju.ops.readPortMoveGeometry(sys,blocks);
        requireTopology(source,result);
        % R2023b snaps connected port blocks to a 5-pixel pin grid. Only the
        % initial proposal may be rounded; history records the actual rectangle.
        % Undo/redo below still requires exact saved rectangles AND wire points.
        offset=result.positions-pos;
        bad=find(any(offset(:,1:2)~=offset(:,3:4),2) | any(abs(offset(:,1:2))>2,2),1);
        if ~isempty(bad)
            error('simunanju:portMove:Placement','%s requested %s, actual %s (before %s).', ...
                getfullname(blocks(bad)),mat2str(pos(bad,:)),mat2str(result.positions(bad,:)),mat2str(source.positions(bad,:)));
        end
        bad=find(fixed & result.anchors~=source.anchors,1);
        if ~isempty(bad)
            [row,~]=ind2sub(size(fixed),bad);
            error('simunanju:portMove:Placement','Stationary pin moved on %s -> %s: old %s, new %s.', ...
                get_param(source.ends(row,1),'Parent'),get_param(source.ends(row,2),'Parent'), ...
                mat2str(source.anchors(row,:)),mat2str(result.anchors(row,:)));
        end
    else
        [result,~] = restorePoints(sys,blocks,goal,false);
    end
catch ME
    errors = compensate(sys,blocks,order(1:attempted),source);
    for k = 1:numel(errors), ME = addCause(ME,errors{k}); end
    rethrow(ME);
end
end

function requireTopology(a,b)
if ~isequal(a.pins,b.pins) || ~isequal(a.numbers,b.numbers) || ~isequal(a.ends,b.ends) || ...
        ~isequal(a.keys,b.keys) || ~isequal(a.labels,b.labels)
    error('simunanju:portMove:Topology','Pin identity or incident line topology changed.');
end
end

function [result,failures] = restorePoints(sys,blocks,goal,bestEffort)
% No Points setter until ALL rectangles and pin anchors are in place. The
% matrix being restored is always the line's Points, not port positions.
failures = {};
[current,lines] = simunanju.ops.readPortMoveGeometry(sys,blocks);
requireTopology(goal,current);
if ~isequal(current.positions,goal.positions) || ~isequal(current.anchors,goal.anchors)
    error('simunanju:portMove:Placement','Refusing to write Points before all blocks and pins are back in place.');
end
for j = 1:numel(lines)
    % Restoring a trunk also moves the first point of its child limbs.
    want = goal.points{j}; old = get_param(lines(j),'Points');
    if isequal(old,want), continue; end
    try
        if goal.branched
            set_param(lines(j),'Points',want);
        else
            writeLine(sys,goal.ends(j,:),lines(j),old,want,goal.anchors(j,:));
        end
    catch ME
        if ~bestEffort, rethrow(ME); end
        failures{end+1} = ME; %#ok<AGROW> % still compensate the other independent trees
    end
end
result = simunanju.ops.readPortMoveGeometry(sys,blocks);
if ~isequal(result,goal)
    err = MException('simunanju:portMove:Readback','Affected geometry differs from the requested snapshot.');
    for j = 1:numel(failures), err = addCause(err,failures{j}); end
    throw(err);
end
end

function writeLine(sys,ends,line,old,want,anchors)
% A line can acquire a different handle when a block moves. Re-resolve the
% existing root/leaf at both ports rather than writing a saved handle.
h = resolveLine(sys,ends);
if h ~= line || ~isequal(get_param(h,'Points'),old)
    error('simunanju:portMove:Conflict','Signal changed before writing its Points.');
end
set_param(h,'Points',want);
h = resolveLine(sys,ends);
got = get_param(h,'Points');
if ~isequal(got,want)
    % Try a pin representation ONLY for an exactly identified extra lead.
    % Never simplify the saved path, round bends, or accept a ±5 px match.
    input = withoutAddedLeads(want,got,anchors);
    if ~isempty(input)
        set_param(h,'Points',input);
        h = resolveLine(sys,ends);
        got = get_param(h,'Points');
    end
end
if ~isequal(got,want)
    error('simunanju:portMove:PointsReadback', ...
        'Non-exact Points on %s -> %s. Expected %s; read %s.', ...
        get_param(ends(1),'Parent'),get_param(ends(2),'Parent'),pointSummary(want),pointSummary(got));
end
end

function input = withoutAddedLeads(want,got,anchors)
% Recognise ONLY the original matrix with one known port anchor inserted
% beside either tip (or both). With a 56 px two-point wire in particular,
% the second row is the destination, not a source stub that can be dropped.
input = []; n = size(want,1); extra = size(got,1)-n;
if extra < 1 || extra > 2, return; end
s = anchors(1:2); d = anchors(3:4);
for atSrc = 0:1
    atDst = extra-atSrc;
    if atDst > 1 || (atSrc && isequal(s,want(1,:))) || (atDst && isequal(d,want(end,:))), continue; end
    expected = [want(1,:); repmat(s,atSrc,1); want(2:end-1,:); repmat(d,atDst,1); want(end,:)];
    if isequal(expected,got)
        input = want;
        if atSrc, input(1,:) = s; end
        if atDst, input(end,:) = d; end
        return
    end
end
end

function h = resolveLine(sys,ends)
h = get_param(ends(1),'Line');
if h <= 0 || get_param(ends(2),'Line') ~= h || ~strcmp(get_param(h,'Parent'),getfullname(sys)) || ...
        get_param(h,'LineParent') ~= -1 || any(get_param(h,'LineChildren') > 0) || ...
        ~isequal(get_param(h,'SrcPortHandle'),ends(1)) || ~isequal(get_param(h,'DstPortHandle'),ends(2))
    error('simunanju:portMove:Topology','Source and receiving pins no longer identify the same unbranched signal.');
end
end

function text = pointSummary(p)
n = size(p,1);
if n <= 12, text = mat2str(p); else, text = sprintf('%d rows (%s ... %s)',n,mat2str(p(1:3,:)),mat2str(p(end-2:end,:))); end
end

function errors = compensate(sys,blocks,attempted,source)
% All moved blocks have been screened for MoveFcn. Attempt the inverse of
% this call only, in reverse order; aggregate failures instead of reporting
% success or abandoning the remaining blocks on the first setter error.
errors = {};
for i = numel(attempted):-1:1
    k = attempted(i);
    try
        if ~isequal(get_param(blocks(k),'Position'),source.positions(k,:))
            set_param(blocks(k),'Position',source.positions(k,:));
        end
    catch ME
        errors{end+1} = ME; %#ok<AGROW>
    end
end
try
    [~,pointErrors] = restorePoints(sys,blocks,source,true); % includes exact incident-only readback
    errors = [errors pointErrors];
catch ME
    errors{end+1} = ME;
end
end
