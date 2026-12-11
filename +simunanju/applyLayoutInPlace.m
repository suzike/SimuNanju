function report = applyLayoutInPlace(r, ctx)
%APPLYLAYOUTINPLACE Write an accepted layout onto the diagram it came from.
%   One click, the way MoRe works: the blocks and lines in the model you are
%   looking at move to the verified geometry, as ONE undo entry. The preview
%   file is an implementation detail - the engine computes on a copy so that a
%   rejected candidate can never damage the model - and is never the deliverable.
%
%   Safety:
%     - only an accepted result can be applied,
%     - a saved model must still be the exact file the preview read (checksum),
%     - an unsaved diagram must still match the semantics recorded when the
%       diagram-only preview was made,
%     - geometry is matched block by block (relative path) and net by net
%       (source port + every destination port). A net that cannot be rebuilt
%       exactly falls back to Simulink's own router and is reported, never
%       guessed,
%     - library-linked and masked blocks are ordinary blocks here: only the
%       instance's Position is written. The library definition and everything
%       inside the block are never touched,
%     - the whole move is one entry in the SimuNanju undo history.
%
%   report.movedBlocks / copiedNets / skippedNets / undo / reason

arguments
    r (1,1) struct
    ctx = []      % optional Context: when given, the move becomes one undo unit
end
report = struct('movedBlocks',0,'copiedNets',0,'skippedNets',0,'routedFallback',0, ...
    'undo',false,'reason','');
if ~isfield(r,'accepted') || ~r.accepted
    error('simunanju:apply:NotAccepted','没有通过门禁的布局，不写回。');
end
if ~isfield(r,'file') || ~isfile(r.file)
    error('simunanju:apply:NoFile','预览文件不存在：%s', r.file);
end
diagramOnly = isfield(r,'kind') && strcmp(r.kind,'diagram-only');
if diagramOnly && isfield(r,'sourceScope') && ~isempty(r.sourceScope)
    live = char(r.sourceScope);
else
    live = char(r.scope);
end
root = bdroot(live);
if ~strcmp(get_param(root,'SimulationStatus'),'stopped')
    error('simunanju:apply:Running','请先停止仿真。');
end
if diagramOnly
    % The preview was made from the live, unsaved diagram: compare semantics.
    if isfield(r,'liveSignature') && ~isempty(r.liveSignature)
        [sem,~] = simunanju.layout.diagramSignature(live);
        if ~isequaln(sem,r.liveSignature)
            error('simunanju:apply:SourceChanged','当前图在预览之后发生了变化，请重新运行自动布局。');
        end
    end
else
    if strcmp(get_param(root,'Dirty'),'on')
        error('simunanju:apply:Unsaved','模型有未保存的修改；预览没有覆盖这些修改，请先保存再应用。');
    end
    if isfield(r,'sourceChecksum') && ~isempty(r.sourceChecksum) && ...
            ~strcmp(r.sourceChecksum, Simulink.getFileChecksum(get_param(root,'FileName')))
        error('simunanju:apply:SourceChanged','源文件在预览之后被修改过，请重新预览。');
    end
end

% Geometry before, for the undo entry.
beforePos = blockPositions(live);
beforePts = linePoints(live);

% The copy is a scratch model; reloading it guarantees we read the published
% file and not a stale in-memory state.
[~,wName] = fileparts(r.file);
if bdIsLoaded(wName), close_system(wName,0); end
w = load_system(r.file);
wClean = onCleanup(@() closeOwned(w)); %#ok<NASGU>
copyScope = char(r.previewScope);
if isempty(copyScope)
    error('simunanju:apply:ScopeMismatch','预览没有记录作用域，无法匹配几何。');
end
if ~strcmp(copyScope,wName) && getSimulinkBlockHandle(copyScope) <= 0
    error('simunanju:apply:ScopeMismatch','预览作用域 %s 不在预览文件中。',copyScope);
end

% A diagram-only copy may be translated by up to one pixel when it was cloned.
off = [0 0];
if diagramOnly && isfield(r,'cloneBlockOffset') && ~isempty(r.cloneBlockOffset)
    off = double(r.cloneBlockOffset(:)');
end

% ---- blocks: match by relative path, copy Position ----
[liveBlocks, copyBlocks] = matchBlocks(live, copyScope);
for k = 1:numel(liveBlocks)
    try
        p = double(get_param(copyBlocks{k},'Position'));
        p = p - [off, off];
        if ~isequal(double(get_param(liveBlocks{k},'Position')), p)
            set_param(liveBlocks{k},'Position',p);
            report.movedBlocks = report.movedBlocks + 1;
        end
    catch
        % A locked instance keeps its geometry; its lines still get rebuilt.
    end
end

% ---- lines: rebuild every net from the copy's geometry ----
BP = blockMatrix(live);
[liveNets, copyNets] = matchNets(live, copyScope);
names = intersect(keys(liveNets), keys(copyNets));
for i = 1:numel(names)
    L = liveNets(names{i}); W = copyNets(names{i});
    snap = netSnapshot(L.root);
    try
        [routes, leaves] = buildRoutes(L, W, copyScope, live, off);
        if isempty(routes), error('simunanju:apply:Unmatched','net leaves do not match'); end
        simunanju.layout.assignTree(L.root, 1:numel(routes), routes, leaves);
        if simunanju.layout.treeDefects(L.root, BP) > 0
            error('simunanju:apply:Defect','rebuilt net has a diagonal or pierces a block');
        end
        report.copiedNets = report.copiedNets + 1;
    catch
        restoreNet(snap);
        % Never leave a net detached from a moved block: let Simulink route it.
        try
            Simulink.BlockDiagram.routeLine(L.root);
            report.routedFallback = report.routedFallback + 1;
        catch
            report.skippedNets = report.skippedNets + 1;
        end
    end
end

% ---- one undo unit ----
afterPos = blockPositions(live);
afterPts = linePoints(live);
if ~isempty(ctx) && ~ctx.DryRun
    ctx.push(sprintf('自动布局（%s）', r.strategy), ...
        @() restoreSnapshot(beforePos, beforePts), ...
        @() restoreSnapshot(afterPos, afterPts));
    report.undo = true;
end
report.reason = sprintf('已写回 %d 个块、%d 条网络', report.movedBlocks, report.copiedNets);
if report.routedFallback > 0
    report.reason = sprintf('%s；%d 条网络改由 Simulink 重新走线', report.reason, report.routedFallback);
end
if report.skippedNets > 0
    report.reason = sprintf('%s；%d 条网络未改写', report.reason, report.skippedNets);
end
end

% ---------------------------------------------------------------------------
function m = blockPositions(scope)
bs = find_system(scope,'SearchDepth',1,'Type','block','Parent',scope);
bs = sort(bs(:));
m = struct('paths',{bs},'pos',{cellfun(@(b) double(get_param(b,'Position')), bs, 'UniformOutput', false)});
end

function BP = blockMatrix(scope)
bs = find_system(scope,'SearchDepth',1,'Type','block','Parent',scope);
if isempty(bs), BP = zeros(0,4); return; end
P = get_param(bs,'Position');
if iscell(P), BP = cell2mat(P); else, BP = reshape(double(P),numel(bs),4); end
end

function m = linePoints(scope)
ls = find_system(scope,'SearchDepth',1,'FindAll','on','Type','line');
ls = sort(ls(:));
m = struct('handles',ls,'pts',{cellfun(@(l) double(get_param(l,'Points')), num2cell(ls), 'UniformOutput', false)});
end

function [lb, cb] = matchBlocks(live, copyScope)
lb = {}; cb = {};
a = find_system(live,'SearchDepth',1,'Type','block','Parent',live); a = sort(a(:));
b = find_system(copyScope,'SearchDepth',1,'Type','block','Parent',copyScope); b = sort(b(:));
ra = cellfun(@(p) p(numel(live)+2:end), a, 'UniformOutput', false);
rb = cellfun(@(p) p(numel(copyScope)+2:end), b, 'UniformOutput', false);
for k = 1:numel(ra)
    j = find(strcmp(rb, ra{k}), 1);
    if isempty(j), continue; end
    lb{end+1,1} = a{k}; %#ok<AGROW>
    cb{end+1,1} = b{j}; %#ok<AGROW>
end
end

function [lb, cb] = matchNets(live, copyScope)
lb = netMap(live); cb = netMap(copyScope);
end

function m = netMap(scope)
% One entry per root line, keyed by "source port | every destination port".
% A net is the whole tree: trunk plus all branches, so trunk geometry is
% rebuilt too and a moved block never leaves a detached first segment.
m = containers.Map('KeyType','char','ValueType','any');
ls = find_system(scope,'SearchDepth',1,'FindAll','on','Type','line');
for i = 1:numel(ls)
    h = ls(i);
    if h <= 0, continue; end
    p = get_param(h,'LineParent');
    if ~isempty(p) && p ~= -1, continue; end
    leaves = leavesOf(h);
    if isempty(leaves), continue; end
    src = get_param(h,'SrcPortHandle');
    if isempty(src) || src <= 0, continue; end
    dk = {};
    for j = 1:numel(leaves)
        d = get_param(leaves(j),'DstPortHandle'); d = d(d > 0);
        for q = 1:numel(d), dk{end+1,1} = endpointKey(d(q),scope); end %#ok<AGROW>
    end
    if isempty(dk), continue; end
    key = [endpointKey(src,scope) '|' strjoin(sort(unique(dk)).', ';')];
    if isKey(m,key), continue; end
    m(key) = struct('root',h,'leaves',leaves);
end
end

function leaves = leavesOf(root)
leaves = zeros(0,1);
stack = root;
while ~isempty(stack)
    h = stack(1); stack(1) = [];
    d = get_param(h,'DstPortHandle');
    if any(d > 0), leaves(end+1,1) = h; end %#ok<AGROW>
    ch = get_param(h,'LineChildren'); ch = ch(ch > 0);
    stack = [stack; ch(:)]; %#ok<AGROW>
end
end

function [routes, leaves] = buildRoutes(L, W, copyScope, live, off)
% Pair each live leaf with the copy leaf carrying the same destination ports,
% then hand assignTree the copy's root-to-leaf polylines.
lk = cell(numel(L.leaves),1); wk = cell(numel(W.leaves),1);
for j = 1:numel(L.leaves), lk{j} = leafKey(L.leaves(j),live); end
for j = 1:numel(W.leaves), wk{j} = leafKey(W.leaves(j),copyScope); end
leaves = zeros(0,1); routes = cell(0,1);
picked = false(numel(W.leaves),1);
for j = 1:numel(L.leaves)
    idx = find(strcmp(wk,lk{j}) & ~picked, 1);
    if isempty(idx), routes = {}; leaves = []; return; end
    picked(idx) = true;
    leaves(end+1,1) = L.leaves(j); %#ok<AGROW>
    routes{end+1,1} = rootPolyline(W.root, W.leaves(idx)) - off; %#ok<AGROW>
end
if numel(leaves) ~= numel(W.leaves), routes = {}; leaves = []; end
end

function k = leafKey(leaf,scope)
d = get_param(leaf,'DstPortHandle'); d = d(d > 0);
k = strjoin(sort(arrayfun(@(p) endpointKey(p,scope), d(:), 'UniformOutput', false)).', ';');
end

function P = rootPolyline(root, leaf)
chain = leaf;
while chain(1) ~= root
    p = get_param(chain(1),'LineParent');
    if isempty(p) || p == -1, break; end
    chain = [p; chain]; %#ok<AGROW>
end
P = double(get_param(root,'Points'));
for k = 2:numel(chain)
    Q = double(get_param(chain(k),'Points'));
    if isempty(Q), continue; end
    if ~isempty(P) && size(Q,1) >= 1 && all(abs(Q(1,:) - P(end,:)) < 0.5)
        Q = Q(2:end,:);
    end
    P = [P; Q]; %#ok<AGROW>
end
end

function k = endpointKey(port,scope)
b = get_param(port,'Parent');
rel = b;
if strncmp(b,scope,numel(scope)) && numel(b) > numel(scope)
    rel = b(numel(scope)+2:end);
end
k = sprintf('%s:%s:%d', rel, get_param(port,'PortType'), portNumber(port));
end

function n = portNumber(port)
n = 0;
ph = get_param(get_param(port,'Parent'),'PortHandles');
t = lower(get_param(port,'PortType'));
switch t
    case 'inport', hs = ph.Inport;
    case 'outport', hs = ph.Outport;
    case 'enable', hs = ph.Enable;
    case 'trigger', hs = ph.Trigger;
    case 'state', hs = ph.State;
    case 'ifaction', hs = ph.Ifaction;
    otherwise, hs = [];
end
for k = 1:numel(hs)
    if hs(k) == port, n = k; return; end
end
end

function snap = netSnapshot(root)
snap = struct('h',{},'pts',{});
stack = root;
while ~isempty(stack)
    h = stack(1); stack(1) = [];
    snap(end+1) = struct('h',h,'pts',double(get_param(h,'Points'))); %#ok<AGROW>
    ch = get_param(h,'LineChildren'); ch = ch(ch > 0);
    stack = [stack; ch(:)]; %#ok<AGROW>
end
end

function restoreNet(snap)
for k = 1:numel(snap)
    if snap(k).h > 0 && ishandle(snap(k).h)
        try, set_param(snap(k).h,'Points',snap(k).pts); catch, end
    end
end
end

function restoreSnapshot(pos, pts)
for k = 1:numel(pos.paths)
    p = pos.paths{k};
    if getSimulinkBlockHandle(p) > 0
        try, set_param(p,'Position',pos.pos{k}); catch, end
    end
end
for k = 1:numel(pts.handles)
    h = pts.handles(k);
    if h > 0 && ishandle(h)
        try, set_param(h,'Points',pts.pts{k}); catch, end
    end
end
end

function closeOwned(h)
if ishandle(h), close_system(h,0); end
end
