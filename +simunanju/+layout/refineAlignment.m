function changed = refineAlignment(scope,relativeNames,opts)
%REFINEALIGNMENT Snap nearby data pins in ONE layer of a loaded, disposable copy.
%   Empty relativeNames means the whole layer; otherwise use exact direct-child
%   path suffixes in this scope (not handles or the editor's current selection).
%   RefineMaxShift defaults to 12 model pixels. Zero disables this candidate;
%   even with a larger public budget it never translates a block more than 20.
%   changed counts translated blocks, NOT accepted trials. The caller supplies
%   the isolated copy, discards it on error, and gates the saved/reloaded result.
%   No saving, reconnecting, general-purpose router, or model-wide arrangement.
if nargin < 2, relativeNames = []; end
if nargin < 3, opts = struct(); end
validateattributes(opts,{'struct'},{'scalar'},mfilename,'opts');
limit = 12;
if isfield(opts,'RefineMaxShift'), limit = opts.RefineMaxShift; end
validateattributes(limit,{'numeric'},{'scalar','real','finite','integer','>=',0,'<=',30},mfilename,'RefineMaxShift');
limit = min(20,double(limit)); changed = 0;
if limit == 0, return; end
scope = getfullname(get_param(scope,'Handle')); checkScope(scope);
blocks = sort(find_system(scope,'SearchDepth',1,'FollowLinks','off','LookUnderMasks','none', ...
    'LookInsideSubsystemReference','off','IncludeCommented','on','MatchFilter',@Simulink.match.allVariants, ...
    'Type','block','Parent',scope));
blocks = blocks(:); n = numel(blocks); selected = true(n,1);
if ~isempty(relativeNames)
    names = string(cellfun(@(p) p(numel(scope)+2:end),blocks,'UniformOutput',false));
    if ~((ischar(relativeNames) && isrow(relativeNames)) || isstring(relativeNames) || iscellstr(relativeNames))
        error('simunanju:refineAlign:Selection','Expected direct-child relative names.');
    end
    wanted = string(relativeNames);
    if ~isvector(wanted) || any(ismissing(wanted(:))) || ~all(ismember(wanted(:),names))
        error('simunanju:refineAlign:Selection','A selected name is not a direct child of this scope.');
    end
    selected = ismember(names,wanted(:));
end
if nnz(selected) < 2, return; end
blocks = cell2mat(values(blocks,'Handle'));
rect = double(cell2mat(values(blocks,'Position')));  % ALL blocks are obstacles
[e,movable] = readEdges(blocks,selected,rect);
if isempty(e.from) || ~any(movable), return; end
shift = plan(e,movable,rect,limit); moved = find(shift ~= 0);
if isempty(moved), return; end

want = rect; want(:,[2 4]) = rect(:,[2 4])+shift;
for k = moved.', set_param(blocks(k),'Position',want(k,:)); end
if ~isequal(double(cell2mat(values(blocks,'Position'))),want)
    error('simunanju:refineAlign:Placement','Unexpected block placement; discard the copy.');
end
% Only these simple internal nets have a moving endpoint. Resolve them afresh:
% Position can replace line handles. Preserve the bend column of surviving jogs;
% if already straight, do not rewrite a line just to remove collinear pin stubs.
for j = reshape(find(shift(e.from) ~= 0 | shift(e.to) ~= 0),1,[])
    q = projected(e.path{j},shift(e.from(j)),shift(e.to(j)));
    s = e.pins(j,1); d = e.pins(j,2); line = simpleLine(s,d);
    p = compact(double(get_param(line,'Points')));
    if ~isequal(p([1 end],:),q([1 end],:))
        error('simunanju:refineAlign:Tips','Actual line tips differ from the translated pins; discard the copy.');
    end
    if ~isequal(p,q)
        set_param(line,'Points',q);
        if ~isequal(compact(double(get_param(simpleLine(s,d),'Points'))),q)
            error('simunanju:refineAlign:Route','Unexpected geometry after aligning pins; discard the copy.');
        end
    end
end
changed = numel(moved);
end

function [e,movable] = readEdges(blocks,selected,rect)
n = numel(blocks); ins = cell(n,1); outs = cell(n,1);
portBlocks = {'Inport','Outport','InportShadow','EnablePort','TriggerPort','ActionPort', ...
    'ResetPort','EventListener','PMIOPort','ModelReference'};
for k = reshape(find(selected),1,[])
    b = blocks(k); type = get_param(b,'BlockType');
    % Masked and library-linked blocks are movable like any other block: an
    % alignment nudge writes Position only and never enters the block.
    if ismember(type,portBlocks) || ~strcmp(get_param(b,'Commented'),'off') || ...
            ~strcmp(get_param(b,'Orientation'),'right') || ~isempty(get_param(b,'MoveFcn'))
        continue
    end
    % A chart is a fixed alignment reference. Never enter or move it.
    if strcmp(type,'SubSystem') && ~plainSubsystem(b)
        if strcmpi(get_param(b,'SFBlockType'),'NONE'),continue;end
        selected(k)=false;
    end
    h = get_param(b,'PortHandles');
    if any(~structfun(@isempty,rmfield(h,{'Inport','Outport'}))), continue; end
    ins{k} = h.Inport(:); outs{k} = h.Outport(:);
end
ip = vertcat(ins{:}); op = vertcat(outs{:});
ii = repelem((1:n)',cellfun(@numel,ins)); oi = repelem((1:n)',cellfun(@numel,outs));
il = cell2mat(values(ip,'Line')); ol = cell2mat(values(op,'Line'));
safeIn = false(size(il)); safeOut = false(size(ol));
% No peer lookup through boundary nets. A potentially movable pin must share
% the same unbranched line with a data pin in the induced subgraph.
[shared,dest] = ismember(ol,il); src = find(shared & ol > 0); dest = dest(src);
m = numel(src); e.from = zeros(m,1); e.to = e.from; e.gap = e.from;
e.pins = zeros(m,2); e.path = cell(m,1); count = 0;
for j = 1:m
    a = src(j); b = dest(j); u = oi(a); v = ii(b); line = ol(a);
    if rect(u,3) >= rect(v,1) || get_param(line,'LineParent') ~= -1 || ...
            any(get_param(line,'LineChildren') > 0) || ~isequal(get_param(line,'SrcPortHandle'),op(a)) || ...
            ~isequal(get_param(line,'DstPortHandle'),ip(b))
        continue
    end
    sp = double(get_param(op(a),'Position')); dp = double(get_param(ip(b),'Position'));
    p = compact(double(get_param(line,'Points')));
    % In R2023b the port API may report the approach point rather than the wire
    % tip. Use its actual Y for the proposal, the real Points tips for writing.
    % A return, excursion outside the pin rows, or multi-step staircase is
    % intentional for our purposes, even if its endpoints happen to be close.
    if size(p,1) < 2 || sp(1) >= dp(1) || sp(1) < rect(u,3) || dp(1) > rect(v,1) || ...
            ~isequal(p([1 end],2),[sp(2);dp(2)]) || any(diff(p(:,1)) < 0) || nnz(diff(p(:,2))) > 1
        continue
    end
    safeIn(b) = true; safeOut(a) = true; count = count+1;
    e.from(count) = u; e.to(count) = v; e.gap(count) = dp(2)-sp(2);
    e.pins(count,:) = [op(a) ip(b)]; e.path{count} = p;
end
e.from = e.from(1:count,:); e.to = e.to(1:count,:); e.gap = e.gap(1:count,:);
e.pins = e.pins(1:count,:); e.path = e.path(1:count,:);
movable = false(n,1); movable([e.from;e.to]) = true; movable = movable & selected;
% Moving EITHER end of a protected wire could shift its authored waypoints or
% a shared junction. Keep those blocks fixed, but allow them to anchor safe pins.
movable(ii(il > 0 & ~safeIn)) = false; movable(oi(ol > 0 & ~safeOut)) = false;
end

function shift = plan(e,movable,rect,limit)
n = size(rect,1); shift = zeros(n,1); current = rect; incident = cell(n,1);
for j = 1:numel(e.from)
    u = e.from(j); v = e.to(j); incident{u}(end+1,1) = j; incident{v}(end+1,1) = j;
end
degree = cellfun(@numel,incident); sink = false(n,1); sink(e.to) = true;
% Fix a jog shared by two pins before shifting two leaves to meet the outlier.
% For a lone wire prefer moving the receiver. No columns/ranks are assigned.
visit = [find(movable & degree>1);find(movable & degree==1 & sink);find(movable & degree==1 & ~sink)];
% Reserve potential travel for other movable boxes when checking a wire lane.
reserved = rect; reserved(:,2) = rect(:,2)-movable*limit; reserved(:,4) = rect(:,4)+movable*limit;
while true
    progress = false;
    for k = visit.'
        if shift(k) ~= 0, continue; end
        ids = incident{k}; u = e.from(ids); v = e.to(ids);
        gap = e.gap(ids)+shift(v)-shift(u); gap(v==k) = -gap(v==k);
        if any(gap == 0), continue; end  % never break a settled horizontal wire
        steps = unique(gap(abs(gap)<=limit));
        % Snap fully to an existing row. A multi-output block can sit
        % between two already bent wires. Preserve every straight wire and
        % require the sum of the remaining offsets to decrease strictly.
        steps = steps(sum(abs(gap-steps.'),1)<sum(abs(gap)));
        if isempty(steps), continue; end
        [~,ord] = sortrows([-sum(gap==steps.',1).',sum(abs(gap-steps.'),1).',abs(steps),steps]);
        for dy = reshape(steps(ord),1,[])
            swept = rect(k,:)+[0 min(0,dy) 0 max(0,dy)];
            if any(abs(swept)>32767), continue; end
            hit = all(current(:,1:2)<swept(3:4) & swept(1:2)<current(:,3:4),2); hit(k) = false;
            if any(hit), continue; end  % includes no-port and non-selected obstacles
            clearPath = true;
            for j = ids.'
                a = e.from(j); b = e.to(j);
                q = projected(e.path{j},shift(a)+dy*(a==k),shift(b)+dy*(b==k));
                boxes = reserved; boxes([a b],:) = [];
                for t = 1:size(q,1)-1
                    lo = min(q(t:t+1,:),[],1); hi = max(q(t:t+1,:),[],1);
                    if any(all(lo<boxes(:,3:4) & boxes(:,1:2)<hi,2)), clearPath = false; break; end
                end
                if ~clearPath, break; end
            end
            if ~clearPath, continue; end
            shift(k) = dy; current(k,[2 4]) = rect(k,[2 4])+dy; progress = true; break
        end
    end
    if ~progress, return; end  % every successful iteration locks at least one new pin pair
end
end

function q = projected(p,du,dv)
% A simple route has at most one nonhorizontal leg after dropping collinear
% stubs. Keep its X column(s); collapse it only if both pin rows now coincide.
y = p(1,2)+du; z = p(end,2)+dv;
if y == z, q = [p(1,1) y;p(end,1) z]; return; end
q = p; startRow = p(:,2)==p(1,2); q(startRow,2) = y; q(~startRow,2) = z;
end

function p = compact(p)
if size(p,1)<2, return; end
p = p([true;any(diff(p,1,1),2)],:); d = diff(p,1,1); a = d(1:end-1,:); b = d(2:end,:);
p(find(a(:,1).*b(:,2)==a(:,2).*b(:,1) & sum(a.*b,2)>0)+1,:) = []; % never hide reversals
end

function line = simpleLine(s,d)
line = get_param(s,'Line');
if line <= 0 || line ~= get_param(d,'Line') || get_param(line,'LineParent') ~= -1 || ...
        any(get_param(line,'LineChildren')>0) || ~isequal(get_param(line,'SrcPortHandle'),s) || ...
        ~isequal(get_param(line,'DstPortHandle'),d)
    error('simunanju:refineAlign:Topology','Signal no longer has its original endpoints; discard the copy.');
end
end

function v = values(h,name)
v = cell(0,1); if isempty(h), return; end
v = get_param(h(:),name); if ~iscell(v), v = {v}; end
v = v(:);
end

function checkScope(scope)
r = bdroot(scope);
if ~strcmp(get_param(r,'BlockDiagramType'),'model') || ~strcmp(get_param(r,'SimulationStatus'),'stopped')
    error('simunanju:refineAlign:Scope','Expected a stopped, isolated model copy.');
end
while ~strcmp(scope,r)
    if ~strcmp(get_param(scope,'BlockType'),'SubSystem') || ~strcmp(get_param(scope,'Mask'),'off') || ...
            ~strcmp(get_param(scope,'StaticLinkStatus'),'none') || ~plainSubsystem(scope)
        error('simunanju:refineAlign:Scope','Expected an ordinary writable subsystem in the copy.');
    end
    scope = get_param(scope,'Parent');
end
end

function tf = plainSubsystem(b)
tf = strcmp(get_param(b,'Permissions'),'ReadWrite') && isempty(get_param(b,'ReferencedSubsystem')) && ...
    strcmpi(get_param(b,'SFBlockType'),'NONE') && strcmp(get_param(b,'Variant'),'off');
end
