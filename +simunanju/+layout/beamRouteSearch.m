function [routes,stats] = beamRouteSearch(seedRoutes,netIds,boxes,opts)
%BEAMROUTESEARCH Jointly reroute orthogonal polylines at fixed endpoints.
%   [routes,stats] = simunanju.layout.beamRouteSearch(d.points,d.tree,boxes)
%   uses the second output of layoutMetrics. Supply each physical limb once,
%   parents included, with the same net ID for all limbs of one source. Empty
%   entries (e.g. deferred edges in a layered solve) are preserved. Rectangles
%   [left top right bottom] may include notes, captions and signal labels.
%   FreeStart permits a branch to leave a junction along a different ray.
%   Movable=false locks a limb and keeps its segments in the conflict tests.
%   No model access. Compare the actual saved line trees after applying a plan.
arguments
    seedRoutes cell
    netIds (:,1) double {mustBeInteger,mustBePositive,mustBeFinite}
    boxes (:,4) double {mustBeReal,mustBeFinite} = zeros(0,4)
    opts.Movable (:,1) logical = true(numel(seedRoutes),1)
    opts.FreeStart (:,1) logical = false(numel(seedRoutes),1)
    opts.BeamWidth (1,1) double {mustBeInteger,mustBePositive,mustBeFinite} = 64
    opts.MaxRoutes (1,1) double {mustBeInteger,mustBePositive,mustBeFinite} = 96
    opts.IsCancelled = []
end
n = numel(seedRoutes);
assert(numel(netIds)==n && numel(opts.Movable)==n && numel(opts.FreeStart)==n, ...
    'simunanju:beam:Size','Each limb needs one net ID and one entry per mask.');
assert(all(boxes(:,3:4)>=boxes(:,1:2),'all'),'simunanju:beam:Rectangle','Invalid obstacle rectangle.');
routes = seedRoutes;
stats = struct('changed',false,'cancelled',false,'reason','','searched',0, ...
    'candidates',0,'expanded',0,'changedIds',zeros(0,1), ...
    'scoreFields',{{'crossings','bends','nearLength','length'}},'before',[],'after',[]);
if n==0 || ~any(opts.Movable), return; end
if ~isempty(opts.IsCancelled) && opts.IsCancelled()
    stats.cancelled = true;
    return
end
old = cell(n,1);
parts = cell(n,1);
shape = zeros(n,2);
for k=1:n
    p = seedRoutes{k};
    if isempty(p)
        parts{k} = zeros(0,4);
        continue
    end
    validateattributes(p,{'numeric'},{'real','finite','2d','ncols',2});
    if any(all(diff(p,1,1)~=0,2))
        stats.reason = 'requires orthogonal seed';
        return
    end
    old{k} = compact(double(p));
    parts{k} = legs(double(p));
    shape(k,:) = [max(0,size(old{k},1)-2),sum(abs(diff(old{k},1,1)),'all')];
end
% Count both sides once. A further route is admitted to the search when a
% shorter path could free up bends even if this route currently crosses none.
pressure = zeros(n,2);
for k=1:n
    if isempty(parts{k}), continue; end
    other = vertcat(zeros(0,4),parts{netIds~=netIds(k)});
    [pressure(k,1),pressure(k,2)] = orthogonalConflicts(parts{k},other);
end
stats.before = [sum(pressure(:,1))/2,sum(shape(:,1)),sum(pressure(:,2))/2,sum(shape(:,2))];
stats.after = stats.before;
ids = find(opts.Movable & (any(pressure>0,2) | shape(:,1)>2 | ...
    (opts.FreeStart & shape(:,1)>1)));
[~,ix] = sortrows([-pressure(ids,:),-shape(ids,:),ids]);
ids = ids(ix(1:min(end,opts.MaxRoutes)));
% Each list includes the original route at index one. An unchanged candidate
% never modifies the caller's stored collinear vertices or empty slots.
choices = cell(n,1);
for k=reshape(ids,1,[])
    if ~isempty(opts.IsCancelled) && opts.IsCancelled()
        stats.cancelled = true;
        return
    end
    other = vertcat(zeros(0,4),parts{netIds~=netIds(k)});
    choices{k} = alternatives(old{k},boxes,other,opts.FreeStart(k));
end
ids = ids(cellfun(@numel,choices(ids))>1);
if isempty(ids), return; end
stats.searched = numel(ids);
stats.candidates = sum(cellfun(@numel,choices(ids)));
% Build the beam one route at a time. The exact full-scene cost is updated by
% subtracting the original limb and adding its replacement. Interactions with
% already selected limbs therefore reflect the joint state. Future routes
% retain their original geometry for ranking, but may still move later.
states = ones(1,numel(ids));
costs = stats.before;
fixed = true(n,1);
fixed(ids) = false;
for step=1:numel(ids)
    if ~isempty(opts.IsCancelled) && opts.IsCancelled()
        stats.cancelled = true;
        return
    end
    k = ids(step);
    list = choices{k};
    count = numel(list);
    fixed(k) = true;
    scope = netIds~=netIds(k);
    options = cellfun(@legs,list,'UniformOutput',false);
    options{1} = parts{k};
    lengths = cellfun(@(p)sum(abs(diff(p,1,1)),'all'),list);
    bends = cellfun(@(p)size(p,1)-2,list);
    lengths(1) = shape(k,2);
    bends(1) = shape(k,1);
    from = repelem((1:size(states,1)).',count);
    pick = repmat((1:count).',size(states,1),1);
    expanded = costs(from,:);
    accepted = true(size(pick));
    for row=1:size(states,1)
        scene = parts;
        for j=1:step-1
            choice = states(row,j);
            if choice>1, scene{ids(j)} = legs(choices{ids(j)}{choice}); end
        end
        others = vertcat(scene{scope});
        peers = vertcat(scene{fixed & scope});
        siblings = scene(fixed & ~scope & (1:n).'~=k);
        [cross,near] = orthogonalConflicts(options{1},others);
        prior = [cross,bends(1),near,lengths(1)];
        for j=2:count
            index = (row-1)*count+j;
            e = options{j};
            [~,~,touch] = orthogonalConflicts(e,peers);
            if touch || hitsSibling(e,siblings)
                accepted(index) = false;
                continue
            end
            [cross,near] = orthogonalConflicts(e,others);
            expanded(index,:) = costs(row,:) + [cross,bends(j),near,lengths(j)] - prior;
        end
        % A previous replacement may touch this route's original path. The
        % replacement is allowed to stay only if this route vacates the slot.
        changed = ids(states(row,:)>1);
        updated = changed(scope(changed));
        [~,~,touch] = orthogonalConflicts(parts{k},vertcat(scene{updated}));
        accepted((row-1)*count+1) = ~touch && ...
            ~hitsSibling(parts{k},scene(changed(~scope(changed))));
    end
    stats.expanded = stats.expanded + numel(pick);
    candidates = find(accepted);
    if isempty(candidates), return; end
    % Keep a low-bend alternative alongside crossing-first solutions. A
    % short dogleg saved here may pay for a long-edge detour at a later step.
    [~,ix] = sortrows(expanded(candidates,[1 3 2 4]));
    if numel(ix)>opts.BeamWidth
        [~,byBends] = sortrows(expanded(candidates,[2 1 3 4]));
        keep = ceil(0.75*opts.BeamWidth);
        ix = unique([ix(1:keep);byBends],'stable');
        ix = ix(1:opts.BeamWidth);
    end
    take = candidates(ix);
    costs = expanded(take,:);
    states = states(from(take),:);
    states(:,step) = pick(take);
end
if ~isempty(opts.IsCancelled) && opts.IsCancelled()
    stats.cancelled = true;
    return
end
% Never use a beam score to buy a new crossing, bend or overlaid span. A
% bounded detour is useful only when a measured conflict actually disappears.
gain = costs < stats.before;
valid = all(costs(:,1:3)<=stats.before(1:3),2) & ...
    ((any(gain(:,1:3),2) & costs(:,4)<=1.03*stats.before(4)) | gain(:,4));
if ~any(valid), return; end
ix = find(valid);
[~,rank] = sortrows(costs(ix,[1 3 2 4]));
best = ix(rank(1));
stats.after = costs(best,:);
stats.changedIds = ids(states(best,:)>1);
for j=find(states(best,:)>1)
    routes{ids(j)} = choices{ids(j)}{states(best,j)};
end
stats.changed = true;
end

function list = alternatives(path,boxes,other,freeStart)
% Rotate or reflect into a local coordinate frame where the destination is
% entered from the left. Generate a straight run, one elbow, one track, or
% a pair of vertical tracks joined by a clear horizontal lane.
list = {path};
if size(path,1)<2, return; end
axis = find(path(end,:)~=path(end-1,:),1);
axes = [axis,3-axis];
signX = sign(path(end,axis)-path(end-1,axis));
transform = [signX,1];
p = path(:,axes).*transform;
s = p(1,:);
d = p(end,:);
direction = sign(p(2,:)-s);
rect = boxes(:,[axes,axes+2]).*[transform,transform];
rect = [min(rect(:,1:2),rect(:,3:4)),max(rect(:,1:2),rect(:,3:4))];
raw = {[s;d]; [s;s(1) d(2);d]};
tracks = unique([other(:,axis);other(:,axis+2)])*signX;
% Sample a wider family around existing vertical corridors. Multi-output
% sources often place several legitimate limbs on one x coordinate. A ±6
% sample only reproduces that crowded corridor, so include wider reserved
% lanes while the full-scene checks reject blocked candidates.
laneOffsets = [-48 -36 -24 -12 -6 6 12 24 36 48];
laneTracks = tracks(:) + laneOffsets;
columns = unique(round([p(:,1);s(1)+8;d(1)-8;mean([s(1),d(1)]); ...
    rect(:,1)-8;rect(:,3)+8;laneTracks(:)]));
columns = columns(columns<=d(1)-6 & columns>=s(1)+6);
[~,ix] = sort(abs(columns-mean([s(1),d(1)])));
% Always try tracks next to the pins, even in a wide corridor containing
% many different vertical runs.
columns = unique([s(1)+8;d(1)-8;columns(ix(1:min(end,16)))],'stable');
for x=reshape(columns(columns>s(1) & columns<d(1)),1,[])
    raw{end+1,1} = [s;x s(2);x d(2);d]; %#ok<AGROW>
end
launch = unique([p(2,1);s(1)+8*direction(1);s(1)+16*direction(1)]);
if freeStart, launch = unique([launch;s(1);s(1)+8;s(1)-8]); end
entry = unique([p(end-1,1);d(1)-8;d(1)-16]);
entry = entry(entry<=d(1)-6);
crossTracks = unique([other(:,3-axis);other(:,5-axis)]);
extra = unique([crossTracks-6;crossTracks+6]);
[~,ix] = sort(abs(extra-s(2))+abs(extra-d(2)));
extra = extra(ix(1:min(end,6)));
for a=reshape(launch,1,[])
    for b=reshape(entry,1,[])
        if a==b, continue; end
        inside = rect(:,1)<max(a,b)+4 & rect(:,3)>min(a,b)-4;
        bands = rect(inside,[2 4])+[-6 6];
        low = min([s(2);d(2);bands(:,1)])-8;
        high = max([s(2);d(2);bands(:,2)])+8;
        rows = simunanju.layout.feasibleRows(low,high,bands,zeros(0,2),s(2),d(2));
        rows = unique(round([rows(1:min(end,8));p(:,2);extra;low;high]),'stable');
        for y=reshape(rows,1,[])
            raw{end+1,1} = [s;a s(2);a y;b y;b d(2);d]; %#ok<AGROW>
        end
    end
end
% Test the entire polyline. A cheap horizontal corridor alone does not make
% its two vertical entry/exit tracks safe. Rank against the original scene
% to retain a bounded, diverse set of options for the joint solve.
quality = inf(numel(raw),5);
for j=1:numel(raw)
    q = compact(raw{j});
    if size(q,1)<2 || q(end-1,2)~=d(2) || q(end-1,1)>=d(1), continue; end
    if ~freeStart && any(sign(q(2,:)-s)~=direction), continue; end
    if ~clearPath(q,rect), continue; end
    q = q.*transform;
    raw{j} = q(:,axes);
    [cross,near,touch] = orthogonalConflicts(legs(raw{j}),other);
    quality(j,:) = [touch,cross,near,size(q,1)-2,sum(abs(diff(q,1,1)),'all')];
end
[~,ix] = sortrows(quality);
for j=reshape(ix,1,[])
    if ~isfinite(quality(j,1)) || numel(list)>=20, break; end
    if ~any(cellfun(@(q)isequal(q,raw{j}),list))
        list{end+1,1} = raw{j}; %#ok<AGROW>
    end
end
end

function ok = clearPath(p,boxes)
steps = diff(p,1,1);
ok = false;
if any(abs(p)>32760,'all') || any(all(steps~=0,2)) || ...
        any(sum(steps(1:end-1,:).*steps(2:end,:),2)<0), return; end
edges = legs(p);
low = min(edges(:,1:2),edges(:,3:4));
high = max(edges(:,1:2),edges(:,3:4));
for j=1:size(edges,1)
    % The first and last tip may terminate on an icon, but no run may lie
    % along its edge or pass through a corner on the way to another pin.
    span = min(high(j,:),boxes(:,3:4))-max(low(j,:),boxes(:,1:2));
    if any(all(span>=0,2) & any(span>0,2)), return; end
    if j>2 && any(all(high(j,:)>=low(1:j-2,:) & low(j,:)<=high(1:j-2,:),2)), return; end
end
ok = true;
end

function hit = hitsSibling(edges,siblings)
hit = false;
for k=1:numel(siblings)
    peer = siblings{k};
    if isempty(peer) || isempty(edges), continue; end
    % Only a point that is a real endpoint on both limbs can be a split.
    junctions = intersect([edges(1,1:2);edges(end,3:4)], ...
        [peer(1,1:2);peer(end,3:4)],'rows');
    peerLow = min(peer(:,1:2),peer(:,3:4));
    peerHigh = max(peer(:,1:2),peer(:,3:4));
    for j=1:size(edges,1)
        low = max(min(edges(j,1:2),edges(j,3:4)),peerLow);
        high = min(max(edges(j,1:2),edges(j,3:4)),peerHigh);
        contacts = all(high>=low,2);
        if ~any(contacts), continue; end
        if any(any(high(contacts,:)~=low(contacts,:),2)) || ...
                ~all(ismember(low(contacts,:),junctions,'rows'))
            hit = true;
            return
        end
    end
end
end

function p = compact(p)
if size(p,1)<2, return; end
p = p([true;any(diff(p,1,1)~=0,2)],:);
d = sign(diff(p,1,1));
p(find(all(d(1:end-1,:)==d(2:end,:),2))+1,:) = [];
end

function e = legs(path)
e = [path(1:end-1,:),path(2:end,:)];
e = e(any(diff(path,1,1)~=0,2),:);
end
