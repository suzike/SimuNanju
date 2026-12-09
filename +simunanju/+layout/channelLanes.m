function ok = channelLanes(scope,opts)
%CHANNELLANES Propose ordered feedback lanes on a DISPOSABLE, loaded clone.
%   ok = simunanju.layout.channelLanes(scope,struct('PreserveRouting',true))
%   true (default): translate blocks; let Simulink carry the existing lines.
%   false: same placement, then route all existing signal roots in this scope.
%   ok means a candidate was applied, NOT that it passed the quality gate.
%   Compare independent clones, including signatures and metrics after reload.
%   A recognition/planning failure returns false before any write. Discard
%   the clone if a Simulink write/router error propagates. Never saves a model.
if nargin < 2, opts = struct(); end
if ~isstruct(opts) || ~isscalar(opts)
    error('simunanju:channelLanes:Options','opts must be a scalar struct.');
end
preserve = true;
if isfield(opts,'PreserveRouting')
    preserve = opts.PreserveRouting;
    if ~((islogical(preserve) || isnumeric(preserve)) && isscalar(preserve) && ...
            isreal(preserve) && (preserve == 0 || preserve == 1))
        error('simunanju:channelLanes:Options','PreserveRouting must be true or false.');
    end
end
probe = false;
if isfield(opts,'Probe')
    probe = opts.Probe;
    if ~((islogical(probe) || isnumeric(probe)) && isscalar(probe) && ...
            isreal(probe) && (probe == 0 || probe == 1))
        error('simunanju:channelLanes:Options','Probe must be true or false.');
    end
    probe = logical(probe);
end
ok = false;
o = laneOptions(opts);
g = readBank(scope);
if isempty(g), return; end
[p,applicable] = planBank(g,o);
if ~applicable, return; end
if probe, ok = true; return; end % applicability only; no model writes
for k = reshape(find(any(p ~= g.pos,2)),1,[])
    set_param(g.blocks(k),'Position',p(k,:));
end
if ~preserve
    % Re-read from source ports AFTER the moves; no cached branch handles.
    roots = cell2mat(params(g.outputs,'Line'));
    if any(roots <= 0) || any(cell2mat(params(roots,'LineParent')) ~= -1)
        error('simunanju:channelLanes:Roots','Cannot resolve the existing signal roots.');
    end
    Simulink.BlockDiagram.routeLine(roots);
end
ok = true;
end

function g = readBank(scope)
% One editor level, closed ordinary data signals. Fail closed instead of
% laying out a partial graph around locked/unknown blocks or dangling lines.
g = []; sys = get_param(scope,'Handle'); root = get_param(bdroot(sys),'Handle');
if ~strcmp(get_param(root,'BlockDiagramType'),'model') || ...
        ~strcmp(get_param(root,'SimulationStatus'),'stopped'), return; end
p = sys;
while ~isequal(p,root)
    if ~strcmp(get_param(p,'BlockType'),'SubSystem') || ~plainSubsystem(p) || ...
            ~strcmp(get_param(p,'StaticLinkStatus'),'none') || strcmp(get_param(p,'Mask'),'on'), return; end
    p = get_param(get_param(p,'Parent'),'Handle');
end
b = find_system(sys,'SearchDepth',1,'FindAll','on','FollowLinks','off', ...
    'LookUnderMasks','none','IncludeCommented','on','Type','block');
b = b(:); b(b == sys) = []; n = numel(b);
if n == 0, return; end
types = params(b,'BlockType'); mux = find(strcmp(types,'Mux')); out = find(strcmp(types,'Outport'));
ins = find(strcmp(types,'Inport'));
if ~isscalar(mux) || ~isscalar(out) || isempty(ins), return; end
% Deliberately narrower than the generic layout: no implicit connectivity,
% physical/control ports, masked/linked blocks, charts or referenced models.
allowed = {'Inport','Outport','Mux','SubSystem','Gain','Sum','Product','Bias', ...
    'Constant','Abs','Signum','Math','MinMax','Logic','RelationalOperator', ...
    'Saturate','DeadZone','Switch','DataTypeConversion','DiscreteFilter', ...
    'DiscreteTransferFcn','DiscreteIntegrator','UnitDelay','Memory','Delay'};
if ~all(ismember(types,allowed)) || ~all(strcmp(params(b,'Orientation'),'right')) || ...
        ~all(strcmp(params(b,'StaticLinkStatus'),'none')) || ~all(strcmp(params(b,'Mask'),'off')) || ...
        ~all(strcmp(params(b,'Commented'),'off')) || ~all(cellfun(@isempty,params(b,'MoveFcn')))
    return
end
for k = reshape(find(strcmp(types,'SubSystem')),1,[])
    if ~plainSubsystem(b(k)), return; end
end
if any(strcmp(params(b([ins;out]),'IsBusElementPort'),'on')), return; end
ports = str2double(params(b(ins),'Port'));
if any(~isfinite(ports)) || numel(unique(ports)) ~= numel(ports), return; end
[~,perm] = sort(ports); ins = ins(perm);
ph = params(b,'PortHandles'); ih = cell(n,1); oh = cell(n,1);
for k = 1:n
    h = ph{k}; other = rmfield(h,{'Inport','Outport'});
    if any(~structfun(@isempty,other)), return; end
    ih{k} = h.Inport(:); oh{k} = h.Outport(:);
end
ip = vertcat(ih{:}); op = vertcat(oh{:});
ni = cellfun(@numel,ih); no = cellfun(@numel,oh);
if ni(mux) < 2 || no(mux) ~= 1 || ni(out) ~= 1 || no(out) ~= 0 || ...
        any(ni(ins) ~= 0 | no(ins) ~= 1), return; end
roots = cell2mat(params(op,'Line'));
if any(roots <= 0), return; end
leaves = params(roots,'DstPortHandle'); leaves = cellfun(@(v) v(:),leaves,'UniformOutput',false);
[found,dst] = ismember(vertcat(leaves{:}),ip);
if ~all(found) || any(cellfun(@isempty,leaves)) || numel(dst) ~= numel(ip) || ...
        numel(unique(dst)) ~= numel(ip), return; end
% Edges indexed by the physical receiving port. A multi-drop source appears
% once per leaf, including repeated destinations at DIFFERENT input pins.
driver = zeros(numel(ip),1);
driver(dst) = repelem((1:numel(op))',cellfun(@numel,leaves));
ob = repelem((1:n)',no); s = ob(driver); t = repelem((1:n)',ni);
in = buckets(t,(1:numel(t))',n); fan = buckets(s,(1:numel(s))',n);
if ~isequal(fan{mux},in{out}), return; end  % actual Mux -> boundary Outport
seeds = s(in{mux});
if numel(unique(seeds)) ~= numel(seeds) || any(ismember(seeds,[ins;mux;out])), return; end
pos = double(cell2mat(params(b,'Position')));
pi = double(cell2mat(params(ip,'Position'))); po = double(cell2mat(params(op,'Position')));
if any(~isfinite([pos(:);pi(:);po(:)])) || any(pos(:,3:4) <= pos(:,1:2),'all'), return; end
g = struct('blocks',b,'outputs',op,'pos',pos,'mux',mux,'out',out,'ins',ins, ...
    's',s,'t',t,'iy',pi(:,2)-pos(t,2),'oy',po(driver,2)-pos(s,2), ...
    'in',{in},'fan',{fan},'seed',seeds,'delay',ismember(types,{'UnitDelay','Delay','Memory'}));
end

function tf = plainSubsystem(h)
tf = strcmpi(get_param(h,'SFBlockType'),'NONE') && isempty(get_param(h,'ReferencedSubsystem')) && ...
    ~strcmp(get_param(h,'Variant'),'on');
end

function [rect,ok] = planBank(g,o)
rect = []; ok = false; n = numel(g.blocks); kRows = numel(g.seed);
% Simultaneous reverse BFS: lock ALL seeds before expanding ANY. Inports
% and the collector are boundaries, not shortcuts through their fan-out.
% Shortest reverse distance wins; ties follow Mux order, then input pin.
owner = zeros(n,1); owner([g.ins;g.mux;g.out]) = -1; owner(g.seed) = (1:kRows)';
queue = zeros(n,1); queue(1:kRows) = g.seed; last = kRows; first = 1;
while first <= last
    v = queue(first); first = first+1;
    for e = reshape(g.in{v},1,[])
        u = g.s(e);
        if owner(u) == 0
            owner(u) = owner(v); last = last+1; queue(last) = u;
        end
    end
end
if any(owner == 0), return; end  % don't guess where unrelated islands go
nodes = queue(1:last); visit = zeros(n,1); visit(nodes) = (1:last)';
% Remove ONLY ranking constraints, never wires. Cut writes into a delay in
% the same feedback SCC. When the readout itself is a delay, cut its local
% reads instead, keeping the collector source at the right of its lane.
local = owner(g.s) > 0 & owner(g.s) == owner(g.t);
cc = conncomp(digraph(g.s(local),g.t(local),[],n)); cc = cc(:);
isSeed = false(n,1); isSeed(g.seed) = true;
cyclic = local & cc(g.s) == cc(g.t);
cut = cyclic & ((g.delay(g.t) & ~isSeed(g.t)) | (g.delay(g.s) & isSeed(g.s)));
feedback = false(n,1); feedback(g.t(cut & g.delay(g.t) & ~isSeed(g.t))) = true;
if any(cellfun(@numel,g.in(feedback)) ~= 1), return; end
forward = local & ~cut; dag = digraph(g.s(forward),g.t(forward),[],n);
if ~isdag(dag), return; end  % cycle without an identifiable state boundary
order = reshape(toposort(dag),1,[]); order = order(owner(order) > 0);
fin = buckets(g.t(forward),find(forward),n); fout = buckets(g.s(forward),find(forward),n);
% Latest possible column before the first use, NOT a topological enumeration
% (which could place a short feed-forward bypass after the entire main path).
tail = -inf(n,1); tail(g.seed) = 0;
for v = fliplr(order)
    e = fout{v};
    if ~isempty(e), tail(v) = max(tail(v),1+max(tail(g.t(e)))); end
end
if any(~isfinite(tail(nodes))), return; end
col = 1+max(tail(nodes))-tail;
% Longest feed-forward chain to each seed. Prefer a non-return feeder at
% the merge; physical receiving pin order deterministically breaks ties.
depth = ones(n,1); prev = zeros(n,1);
for v = order
    e = fin{v};
    if isempty(e), continue; end
    plain = ~feedback(g.s(e)); if any(plain), e = e(plain); end
    [d,i] = max(depth(g.s(e))); prev(v) = e(i); depth(v) = d+1;
end
spine = false(n,1); top = nan(n,1); wire = nan(n,1); pins = g.in{g.mux};
for j = 1:kRows
    v = g.seed(j); e = pins(j); y = 0; % relative to actual seed output pin
    while true
        spine(v) = true; wire(v) = y; top(v) = y-g.oy(e); e = prev(v);
        if e == 0, break; end
        y = top(v)+g.iy(e); v = g.s(e);
    end
end
% Attach side branches to a real receiving pin in the very next column.
anchor = zeros(n,1);
for v = reshape(nodes(~spine(nodes)),1,[])
    e = fout{v}; e = e(col(g.t(e)) == col(v)+1);
    primary = spine(g.t(e)); if any(primary), e = e(primary); end
    [~,i] = min(visit(g.t(e))); anchor(v) = e(i);
end
[~,~,bin] = unique([col(nodes),owner(nodes)],'rows'); groups = buckets(bin,nodes,max(bin));
h = g.pos(:,4)-g.pos(:,2); w = g.pos(:,3)-g.pos(:,1); slot = ones(n,1);
returning = feedback & ~spine; clearY = o.StackClearance;
for i = numel(groups):-1:1  % by descending column: attachment already placed
    ids = groups{i}; main = ids(spine(ids)); side = ids(~spine(ids)); axisY = 0;
    if ~isempty(main), axisY = wire(main); slot(side) = 2; end
    side = side(~returning(side)); e = anchor(side);
    wants = top(g.t(e))+g.iy(e); top(side) = wants-g.oy(e);
    [~,ord] = sortrows([wants,visit(side)]); sorted = side(ord); above = wants(ord) < axisY;
    % A staggered side column can align two close pins without overlapping
    % their boxes. Keep the primary wire clear through that side column.
    upper = axisY-clearY; lower = axisY+clearY;
    for v = reshape(flipud(sorted(above)),1,[])
        top(v) = min(top(v),upper-h(v)); upper = top(v)-clearY;
    end
    for v = reshape(sorted(~above),1,[])
        top(v) = max(top(v),lower); lower = top(v)+h(v)+clearY;
    end
end
ordinary = nodes(~returning(nodes));
floorY = accumarray(owner(ordinary),top(ordinary)+h(ordinary),[kRows,1],@max);
for i = 1:numel(groups)
    ids = groups{i}; states = ids(returning(ids));
    if isempty(states), continue; end
    same = ids(~returning(ids) & slot(ids) == slot(states(1)));
    lower = max([-inf;top(same)+h(same)+clearY]);
    for v = reshape(states,1,[])
        e = anchor(v);
        % Below the main/side boxes, but BEFORE its earliest consumer. Only
        % the write-back needs to return; the delay's fan-out goes forward.
        top(v) = max(lower,max(top(g.t(e))+g.iy(e),floorY(owner(v))+clearY)-g.oy(e));
        lower = top(v)+h(v)+clearY;
    end
end
% Same pitch and one output column across all channels. Retain a usable
% original pitch/anchor when available to limit damage to existing trunks.
oldPin = g.pos(g.seed,2)+g.oy(pins); pitch = ceil(max(top(nodes)+h(nodes))-min(top(nodes))+o.RowClearance);
if all(diff(oldPin) > 0), pitch = max(pitch,round(median(diff(oldPin)))); end
steps = (0:kRows-1)'*pitch; row = round(median(oldPin-steps))+steps;
y = top; y(nodes) = row(owner(nodes))+top(nodes);
% Separate the two tracks only in columns that actually need a sidecar.
L = max(col(nodes)); c = col(nodes); gap = o.LaneGap;
w1 = accumarray(c,w(nodes).*(slot(nodes)==1),[L,1],@max);
w2 = accumarray(c,w(nodes).*(slot(nodes)==2),[L,1],@max);
sideX = (w1+o.SideOffset).*(w2 > 0); widths = max(w1,sideX+w2);
main = find(spine); preferred = accumarray(col(main),g.pos(main,1),[L,1],@median,NaN);
x = nan(n,1); x(g.ins) = min(g.pos(g.ins,1)); nextX = x(g.ins(1))+max(w(g.ins))+gap;
left = zeros(L,1);
for j = 1:L
    left(j) = nextX;
    if isfinite(preferred(j)), left(j) = max(nextX,min(preferred(j),nextX+2*gap)); end
    nextX = left(j)+widths(j)+gap;
end
x(nodes) = left(c)+sideX(c).*(slot(nodes)==2);
x(g.mux) = max(nextX+4*ceil(kRows/2),min(g.pos(g.mux,1),nextX+2*gap));
y(g.mux) = round((row(1)+row(end)-g.iy(pins(1))-g.iy(pins(end)))/2);
e = g.in{g.out}; y(g.out) = y(g.mux)+g.oy(e)-g.iy(e);
x(g.out) = max(x(g.mux)+w(g.mux)+gap,min(g.pos(g.out,1),x(g.mux)+w(g.mux)+3*gap));
% Pin common inputs to ONE left edge, in port-number order. Aim at an
% actual middle consumer rather than the midpoint between two lane rows.
lower = -inf;
for v = reshape(g.ins,1,[])
    e = g.fan{v}; aims = sort(y(g.t(e))+g.iy(e)-g.oy(e));
    y(v) = max(lower,aims(ceil(end/2))); lower = y(v)+h(v)+clearY;
end
xy = round([x y]); wh = [w h]; lo = min(xy,[],1); hi = max(xy+wh,[],1);
if any(~isfinite(xy),'all') || any(hi-lo > 32760-16), return; end
shift = min(max([0 0],16-lo),32760-hi); xy = xy+shift;
rect = [xy xy+wh]; ok = true;
end

function o = laneOptions(opts)
% Defaults reproduce the compact layout; callers may widen gaps for label room.
o = struct('LaneGap',48,'RowClearance',16,'StackClearance',6,'SideOffset',14);
names = fieldnames(o);
for k = 1:numel(names)
    if ~isfield(opts,names{k}), continue; end
    v = opts.(names{k});
    if ~(isnumeric(v) && isscalar(v) && isreal(v) && isfinite(v) && v >= 0 && v <= 400)
        error('simunanju:channelLanes:Options','%s must be a finite scalar in [0,400].',names{k});
    end
    o.(names{k}) = double(v);
end
end

function values = params(handles,key)
values = get_param(handles(:),key);
if ~iscell(values), values = {values}; end
values = values(:);
end

function groups = buckets(key,values,n)
% Stable edge lists without an N-by-N matrix or a scan per seed/column.
groups = repmat({zeros(0,1)},n,1);
if isempty(key), return; end
[key,ix] = sort(key(:)); first = [1;find(diff(key))+1];
groups(key(first)) = mat2cell(reshape(values(ix),[],1),diff([first;numel(key)+1]),1);
end
