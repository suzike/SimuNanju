function changed = routeTerminalSegments(scope,maxAddedBends,isCancelled)
%ROUTETERMINALSEGMENTS Repair diagonal leaves in ONE layer of a disposable copy.
%   changed = simunanju.layout.routeTerminalSegments(copyScope,maxAddedBends)
%   counts edited leaves, not bends or accepted trials. The optional budget
%   (default Inf) caps the SUM of positive leaf bend increases; no refunds.
%   Zero permits equal/fewer bends. Leaves hitting non-endpoint blocks go first.
%   The caller owns the loaded isolated copy; scope does not establish file
%   provenance. Never saves. On error discard the trial. Gate the reloaded
%   result and its signature against the ORIGINAL baseline.
if nargin < 2, maxAddedBends = Inf; end
if nargin < 3, isCancelled = []; end
if ~isnumeric(maxAddedBends) || ~isreal(maxAddedBends) || ~isscalar(maxAddedBends) || ...
        ~(maxAddedBends >= 0 && maxAddedBends == fix(maxAddedBends))
    error('simunanju:terminals:BendBudget','maxAddedBends must be a nonnegative integer or Inf.');
end
remaining = double(maxAddedBends); changed = 0;
sys = get_param(scope,'Handle'); root = get_param(bdroot(sys),'Handle');
if ~strcmp(get_param(root,'BlockDiagramType'),'model') || ~strcmp(get_param(root,'SimulationStatus'),'stopped')
    error('simunanju:terminals:Scope','Expected a stopped, isolated model copy.');
end
ancestor = sys;
while ancestor ~= root
    if ~strcmp(get_param(ancestor,'BlockType'),'SubSystem') || ~strcmp(get_param(ancestor,'StaticLinkStatus'),'none') || ...
            strcmp(get_param(ancestor,'Mask'),'on') || ~isempty(get_param(ancestor,'ReferencedSubsystem')) || ...
            ~strcmp(get_param(ancestor,'Permissions'),'ReadWrite') || ~strcmpi(get_param(ancestor,'SFBlockType'),'NONE') || ...
            strcmp(get_param(ancestor,'Variant'),'on')
        error('simunanju:terminals:Scope','Expected an ordinary writable subsystem in the copy.');
    end
    ancestor = get_param(get_param(ancestor,'Parent'),'Handle');
end
[h,parent,net] = forest(sys);
if isempty(h), return; end
old = params(h,'Points'); want = old; wires = cell(size(h)); diagonal = false(size(h));
for k = 1:numel(h)
    e = edges(double(old{k})); wires{k} = [e,repmat([net(k) k],size(e,1),1)];
    diagonal(k) = any(all(abs(e(:,3:4)-e(:,1:2)) > 0.5,2));
end
leaf = ~ismember(h,parent); fan = accumarray(net(leaf),1);
ids = find(leaf & diagonal & fan(net) <= 3);  % large trunks AND their leaves stay as obstacles
if isempty(ids), return; end
blocks = find_system(sys,'SearchDepth',1,'FindAll','on','LookUnderMasks','all','FollowLinks','off', ...
    'IncludeCommented','on','Type','block');
blocks = blocks(:); blocks(blocks == sys) = [];
rect = [double(cell2mat(params(blocks,'Position'))), blocks];
scene = vertcat(wires{:}); dest = zeros(size(h)); edited = false(size(h));
ends = cell(size(h)); urgent = false(size(h));
for k = ids(:).'
    if ~isempty(isCancelled) && isCancelled(), return; end
    p = double(old{k}); p = p([true;any(diff(p,1,1),2)],:);
    [t,ok] = terminals(p,h(k),h(net(k)),parent(k) == 0); if ~ok, continue; end
    ends{k} = t;
    other = rect(rect(:,5) ~= t.driver & rect(:,5) ~= t.dst,:);
    e = wires{k};
    for j = 1:size(e,1)
        if any(blockHits(e(j,1:2),e(j,3:4),other)), urgent(k) = true; break; end
    end
end
ids = ids(~cellfun(@isempty,ends(ids)));
for k = [ids(urgent(ids));ids(~urgent(ids))].'  % stable in each priority class
    if ~isempty(isCancelled) && isCancelled(), return; end  % no writes before the full search completes
    p = double(old{k}); t = ends{k}; options = paths(p,t,rect);
    [best,spent] = choose(p,options,t,rect,scene(scene(:,6) ~= k,:),net(k),remaining);
    if isempty(best), continue; end
    remaining = remaining-spent;
    want{k} = best; edited(k) = true; dest(k) = t.port;
    e = edges(best); scene = [scene(scene(:,6) ~= k,:); e,repmat([net(k) k],size(e,1),1)];
end
if ~any(edited), return; end
roots = h(unique(net(edited))); sources = params(roots,'SrcPortHandle');
% Resolve each leaf again at its receiving pin; never replay a stale handle.
for k = reshape(find(edited),1,[])
    line = get_param(dest(k),'Line');
    if line ~= h(k) || ~isequal(get_param(line,'Points'),old{k})
        error('simunanju:terminals:StaleLeaf','Leaf changed before its write; discard the copy.');
    end
    set_param(line,'Points',want{k});
end
% Detect incidental changes to junctions, siblings and untouched orthogonal
% routes. Some releases materialize collinear pin stubs on an edited leaf.
[after,up] = forest(sys); [found,idx] = ismember(h,after);
if numel(after) ~= numel(h) || ~all(found) || ~isequal(parent,up(idx))
    error('simunanju:terminals:TreeChanged','Line-tree handles or parents changed; discard the copy.');
end
if ~isequal(params(roots,'SrcPortHandle'),sources) || ...
        ~isequal(cell2mat(params(dest(edited),'Line')),h(edited))
    error('simunanju:terminals:EndpointChanged','Signal endpoint changed; discard the copy.');
end
actual = params(h,'Points');
for k = 1:numel(h)
    if edited(k), actual{k} = compact(double(actual{k})); end
    if ~isequal(actual{k},want{k})
        error('simunanju:terminals:Readback','Unexpected Points on line %.17g; discard the copy.',h(k));
    end
end
changed = nnz(edited);
end

function [h,parent,net] = forest(sys)
r = get_param(sys,'Lines'); h = zeros(0,1);
if ~isempty(r), h = reshape([r.Handle],[],1); end
parent = zeros(size(h)); net = (1:numel(h)).'; first = 1;
while first <= numel(h)
    last = numel(h); rows = (first:last).'; kids = params(h(rows),'LineChildren');
    for j = 1:numel(kids), v = kids{j}(:); kids{j} = v(v > 0); end
    next = vertcat(kids{:}); if isempty(next), break; end
    from = repelem(rows,cellfun(@numel,kids));
    parent = [parent;reshape(h(from),[],1)]; net = [net;reshape(net(from),[],1)];
    h = [h;next(:)]; first = last+1;
end
end

function v = params(h,key)
v = cell(0,1); if isempty(h), return; end
v = get_param(h(:),key); if ~iscell(v), v = {v}; end
v = v(:);
end

function [t,ok] = terminals(p,h,root,atSource)
% Port positions constrain the approach; they NEVER replace either Points tip.
ok = false; t = []; a = p(1,:); b = p(end,:); last = b-p(end-1,:);
d = get_param(h,'DstPortHandle'); s = get_param(root,'SrcPortHandle');
if ~isscalar(d) || d <= 0 || ~isscalar(s) || s <= 0 || last(1) <= 0, return; end
if ~strcmpi(get_param(d,'PortType'),'inport') || ~strcmpi(get_param(s,'PortType'),'outport'), return; end
db = get_param(get_param(d,'Parent'),'Handle'); pin = double(get_param(d,'Position'));
box = double(get_param(db,'Position'));
if ~strcmp(get_param(db,'Orientation'),'right') || pin(2) ~= b(2) || pin(1) > b(1) || ...
        pin(1) >= (box(1)+box(3))/2, return; end % not a left-side data input
entry = min(b(1)-1,pin(1));
if last(2) == 0 && last(1) <= 16, entry = min(entry,p(end-1,1)); end % retain the entire short stub
driver = get_param(get_param(s,'Parent'),'Handle'); sb = 0; dir = sign(p(2,:)-a); lead = 1;
if atSource
    sb = driver; pin = double(get_param(s,'Position'));
    dirs = [1 0;-1 0;0 1;0 -1]; dir = dirs(strcmp(get_param(sb,'Orientation'),{'right','left','down','up'}),:);
    if isempty(dir) || cross2(pin-a,dir) ~= 0 || dot(pin-a,dir) < 0, return; end
    lead = max(1,dot(pin-a,dir));
elseif all(dir ~= 0)
    dir = [0 0]; % diagonal launch: any unused junction ray, NOT the root port direction
end
t = struct('a',a,'b',b,'port',d,'driver',driver,'src',sb,'dst',db,'entry',entry,'dir',dir,'lead',lead); ok = true;
end

function routes = paths(p,t,rect)
% Up to 5 launch columns, 4 approach columns and 7 rows (both sides even
% for backward feedback). At most 151 raw paths; all trials are numeric.
a = t.a; b = t.b; gap = 8; lo = min(a,b)-64; hi = max(a,b)+64;
r = rect(all(rect(:,3:4) >= lo & rect(:,1:2) <= hi,2),:);
xs = [r(:,1)-gap;r(:,3)+gap;p(2:end-1,1)]; ys = [r(:,2)-gap;r(:,4)+gap;p(2:end-1,2)];
step = max(t.lead,gap); c = min(t.entry,b(1)-gap); mid = round((a(1)+c)/2);
from = unique([a(1);a(1)-step;a(1)+step;near(xs,a(1),lo(1),a(1)-1,1);near(xs,a(1),a(1)+1,hi(1),1)],'stable');
to = unique([c;c-gap;near([xs;mid],mid,lo(1),c,1);near(xs,c,lo(1),c,1)],'stable');
y0 = min(a(2),b(2)); y1 = max(a(2),b(2));
ys = unique([y0-gap;y1+gap;round((y0+y1)/2);near(ys,y0,lo(2),y0-1,2);near(ys,y1,y1+1,hi(2),2)],'stable');
routes = {}; add([a;b]); add([a;a(1) b(2);b]);
for x = unique([from;to]).', add([a;x a(2);x b(2);b]); end
for y = ys.'
    for u = from.'
        for v = to.', add([a;u a(2);u y;v y;v b(2);b]); end
    end
end
    function add(q)
        q = compact(q); n = size(q,1); d = diff(q,1,1);
        if n < 2 || any(abs(q(:)) > 32760) || any(all(d ~= 0,2)) || ...
                q(end-1,2) ~= b(2) || q(end-1,1) > t.entry, return; end
        if any(t.dir) && (~isequal(sign(d(1,:)),t.dir) || dot(d(1,:),t.dir) < t.lead), return; end
        if any(cross2(d(1:end-1,:),d(2:end,:)) == 0), return; end % remaining collinear turn is a U-turn
        low = min(q(1:end-1,:),q(2:end,:)); high = max(q(1:end-1,:),q(2:end,:));
        for j = 3:n-1  % orthogonal edges: inclusive boxes also detect a self-touch
            if any(all(high(1:j-2,:) >= low(j,:) & low(1:j-2,:) <= high(j,:),2)), return; end
        end
        routes{end+1,1} = q;
    end
end

function x = near(x,target,lo,hi,n)
x = unique(x(x >= lo & x <= hi)); [~,i] = sort(abs(x-target)); x = reshape(x(i(1:min(end,n))),[],1);
end

function p = compact(p)
if size(p,1) < 2, return; end
p = p([true;any(diff(p,1,1),2)],:); d = diff(p,1,1); u = d(1:end-1,:); v = d(2:end,:);
p(find(cross2(u,v) == 0 & sum(u.*v,2) > 0)+1,:) = []; % same ray only: keep reversals visible
end

function e = edges(p)
if size(p,1) < 2, e = zeros(0,4); return; end
e = [p(1:end-1,:),p(2:end,:)]; e = e(any(diff(p,1,1),2),:);
end

function [best,spent] = choose(old,options,t,rect,scene,net,remaining)
best = []; spent = 0; if isempty(options), return; end
bends = cellfun(@bendCount,options); increase = max(0,bends-bendCount(old));
affordable = increase <= remaining; if ~any(affordable), return; end
routes = [{old};options(affordable)]; bends = [0;bends(affordable)]; increase = [0;increase(affordable)];
legs = cellfun(@edges,routes,'UniformOutput',false);
% Most candidates share edges. Price each distinct directed edge only once.
[table,~,id] = unique(vertcat(legs{:}),'rows'); n = cellfun(@(e) size(e,1),legs);
parts = mat2cell(id,n,1); cost = edgeCosts(table,t,rect,scene,net); score = zeros(numel(n),4);
for k = 1:numel(n), score(k,:) = sum(cost(parts{k},:),1); end
% Do not spend crossings or block hits on squaring a diagonal. Among legal
% routes minimize compulsory pin hits, then bends, true crossings and length.
ok = find(score(:,1) == 0 & score(:,2) <= score(1,2) & score(:,3) <= score(1,3)); ok(ok == 1) = [];
if isempty(ok), return; end
[~,order] = sortrows([score(ok,2),bends(ok),score(ok,3:4)]); take = ok(order(1));
best = routes{take}; spent = increase(take);
end

function n = bendCount(p)
% Same segment filter and strict >45 degree test as layoutMetrics (including U-turns).
d = diff(p,1,1); d = d(any(abs(d) > 0.5,2),:); u = d(1:end-1,:); v = d(2:end,:);
n = nnz(abs(cross2(u,v)) > sum(u.*v,2));
end

function hit = blockHits(a,b,r)
% layoutMetrics' open rectangles, including exact clipping for old diagonals.
low = r(:,1:2)+0.5; high = r(:,3:4)-0.5; d = b-a;
hit = all(low < high & max(a,b) > low & min(a,b) < high,2);
if all(d ~= 0) && any(hit)
    u = (low(hit,:)-a)./d; w = (high(hit,:)-a)./d;
    hit(hit) = max(0,max(min(u,w),[],2)) < min(1,min(max(u,w),[],2));
end
end

function cost = edgeCosts(e,t,r,s,net)
% Columns: illegal contact/obstacle, hit segment, proper foreign crossings, length.
lo = min(e(:,1:2),e(:,3:4)); hi = max(e(:,1:2),e(:,3:4)); window = [min(lo,[],1),max(hi,[],1)];
slo = min(s(:,1:2),s(:,3:4)); shi = max(s(:,1:2),s(:,3:4));
in = all(shi >= window(1:2) & slo <= window(3:4),2);
s = s(in,:); slo = slo(in,:); shi = shi(in,:); v = s(:,3:4)-s(:,1:2); len = hypot(v(:,1),v(:,2));
r = r(all(r(:,3:4) >= window(1:2) & r(:,1:2) <= window(3:4),2),:);
rlo = r(:,1:2)+0.5; rhi = r(:,3:4)-0.5;
% Only unavoidable pin penetration on the terminal edge of its OWN block.
atA = r(:,5) == t.src & all(t.a > rlo & t.a < rhi,2);
atB = r(:,5) == t.dst & all(t.b > rlo & t.b < rhi,2);
cost = zeros(size(e,1),4);
for k = 1:size(e,1)
    a = e(k,1:2); b = e(k,3:4); d = b-a; L = hypot(d(1),d(2));
    hit = blockHits(a,b,r);
    forbidden = any(~((atA(hit) & isequal(a,t.a)) | (atB(hit) & isequal(b,t.b))));
    j = find(all(shi >= lo(k,:) & slo <= hi(k,:),2)); q = s(j,1:2)-a; f = v(j,:);
    den = cross2(d,f); along = cross2(q,d); parallel = den == 0;
    % Closed-box overlap + collinearity: even a one-pixel shared run is not
    % a crossing-free channel. Opposite rays may meet at the actual junction.
    col = parallel & along == 0; [~,axis] = max(abs(d));
    overlap = min(hi(k,axis),shi(j,axis))-max(lo(k,axis),slo(j,axis));
    joint = isequal(a,t.a) & s(j,5) == net & cross2(q,f) == 0 & ...
        all(slo(j,:) <= a & a <= shi(j,:),2);
    forbidden = forbidden || any(col & (overlap > 0 | ~joint));
    use = ~parallel; j = j(use); joint = joint(use);
    u = cross2(q(use,:),f(use,:))./den(use); w = along(use)./den(use);
    meet = u >= 0 & u <= 1 & w >= 0 & w <= 1;
    proper = u > 0.5/L & u < 1-0.5/L & w > 0.5./len(j) & w < 1-0.5./len(j);
    crossing = proper & s(j,5) ~= net;
    forbidden = forbidden || any(meet & ~crossing & ~joint); % also reject fake zeroes at other nets' corners
    cost(k,:) = [forbidden,any(hit),nnz(crossing),L];
end
end

function z = cross2(u,v)
z = u(:,1).*v(:,2)-u(:,2).*v(:,1);
end
