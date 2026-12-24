function [changed,detail] = selectedLayout(scope,relativeNames,mode,opts)
%SELECTEDLAYOUT One candidate on a disposable loaded copy. Never saves.
%   changed = number of translated blocks + number of explicitly edited nets;
%   NOT an acceptance verdict. Discard the copy on error. The caller owns the
%   semantic/quality checks, including checks after saving and reopening.
%   opts is a scalar struct; auto reads HGap, VGap and OrderIterations.
%
%   auto: layer each connected component of the induced data-port graph;
%     keep its own canvas anchor, size and isolated blocks. Outside blocks
%     can veto a placement, never supply a peer, column or target port Y.
%   refine: only originally overlapping selected non-interface blocks, at
%     most 50 px per axis from the starting rectangle, with no resizing.
%   route: no block writes. Auto/refine also try this routing pass. It
%     shortens existing forward, unbranched internal signals. No topology
%     edits or tree router: shared trunks, feedback and boundary signals are
%     never explicitly redrawn. Simulink can carry them when a block moves.
%   align: only adjacent, already roughly level selected data peers are Y
%     targets (refineAlignment). RefineMaxShift defaults to 12 px (max 30).
%     No X/size change; a block cannot pass an originally separate row in
%     the same column. A selected subsystem is a box, never a new scope.
if nargin < 4, opts = struct(); end
if ~isstruct(opts) || ~isscalar(opts), error('simunanju:selection:Options','Expected an options struct.'); end
mode = string(mode);
if ~isscalar(mode) || ~ismember(mode,["selection-auto","selection-refine","selection-route","selection-align"])
    error('simunanju:selection:Mode','Unknown selection layout strategy.');
end
scope = getfullname(get_param(scope,'Handle')); root = bdroot(scope);
if ~strcmp(get_param(root,'BlockDiagramType'),'model') || ~strcmp(get_param(root,'SimulationStatus'),'stopped')
    error('simunanju:selection:Scope','Expected a stopped, disposable model copy.');
end
[guard,v] = simunanju.layout.selectionGuard(scope,relativeNames);
names = guard.selection; ids = find(v.selected); old = v.rect(ids,:);
changed = 0; detail = struct('mode',char(mode),'movedBlocks',strings(0,1),'routedSignals',strings(0,1), ...
    'boundaryNets',nnz(v.boundary),'mixedDestinationNets',nnz(v.mixedSinks),'boundaryGeometryChanged',false);
if isempty(ids), return; end
stage = v; proposed = old;
if mode == "selection-auto" || mode == "selection-refine"
    g = induced(v,ids); fixed = v.rect(~v.selected,:);
    if mode == "selection-auto"
        proposed = autoPlan(g,old,[fixed;v.noteRect],opts);
    else
        proposed = refinePlan(g,old,fixed,v.noteRect);
    end
    moving = find(any(proposed~=old,2)); checkMoveCallbacks(v.blocks(ids(moving)));
    for k = moving.', set_param(v.blocks(ids(k)),'Position',proposed(k,:)); end
    if ~isempty(moving)
        % Position changes can move junctions or invalidate line handles. Never
        % route using the old scene; refuse collateral changes to fixed limbs.
        [middle,stage] = simunanju.layout.selectionGuard(scope,names); assertFixed(guard,middle);
    end
end
if mode == "selection-align"
    checkMoveCallbacks(v.blocks(ids)); simunanju.layout.refineAlignment(scope,names,opts);
else
    detail.routedSignals = routeInside(stage);
end
[finalGuard,last] = simunanju.layout.selectionGuard(scope,names); assertFixed(guard,finalGuard);
actual = last.rect(last.selected,:);
if ~isequal(old(:,3:4)-old(:,1:2),actual(:,3:4)-actual(:,1:2))
    error('simunanju:selection:Readback','Block resized during a translation; discard the copy.');
end
if mode == "selection-align"
    dy = actual(:,2)-old(:,2); limit = min(30,option(opts,'RefineMaxShift',12));
    if any(actual(:,1)~=old(:,1)) || any(abs(dy)>limit)
        error('simunanju:selection:Readback','Y alignment changed a column or exceeded its shift limit.');
    end
    for k = reshape(find(dy~=0),1,[])
        b = old(k,:); lane = v.rect(:,1)<b(3) & b(1)<v.rect(:,3);
        below = lane & v.rect(:,2)>=b(4); above = lane & v.rect(:,4)<=b(2);
        if any(last.rect(below,2)<actual(k,4)) || any(last.rect(above,4)>actual(k,2))
            error('simunanju:selection:RowOrder','Alignment crossed a previously separate row.');
        end
    end
else
    % R2023b can snap a connected block to a 5-pixel pin grid. Validate
    % ACTUAL movements/collisions; never grant tolerance to a fixed block.
    requested = any(proposed~=old,2); dxdy = actual(:,1:2)-old(:,1:2);
    if any(any(dxdy~=0,2) & ~requested) || any(abs(actual-proposed)>2,'all') || ...
            (mode=="selection-refine" && any(abs(dxdy)>50,'all'))
        error('simunanju:selection:Readback','Block translation exceeded its allowed envelope; discard the copy.');
    end
    for k = reshape(find(requested),1,[])
        other = [actual([1:k-1 k+1:end],:);v.rect(~v.selected,:);v.noteRect];
        hitOther = overlaps(actual(k,:),other);
        if any(hitOther)
            error('simunanju:selection:Collision', ...
                'Placed block %s collides after pin snapping in selection(%d): %s hits %s.', ...
                char(v.names(ids(k))), numel(ids), mat2str(actual(k,:)), ...
                mat2str(other(hitOther,:)));
        end
    end
end
detail.movedBlocks = names(any(old~=actual,2));
detail.boundaryGeometryChanged = ~isequal(v.boundarySegments,last.boundarySegments);
if isempty(detail.movedBlocks) && detail.boundaryGeometryChanged
    error('simunanju:selection:Boundary','A route-only edit changed a boundary network; discard the copy.');
end
changed = numel(detail.movedBlocks)+numel(detail.routedSignals);
end

function assertFixed(before,after)
if ~isequaln(before,after)
    error('simunanju:selection:OutsideChanged','Fixed blocks, annotations or protected line points changed; discard the copy.');
end
end

function checkMoveCallbacks(blocks)
for h = blocks(:).'
    if ~isempty(get_param(h,'MoveFcn')), error('simunanju:selection:Callback','Will not move a block with a MoveFcn.'); end
end
end

function g = induced(v,ids)
% Start from selected pins. Include a selected->selected connection even
% when a different leaf of that source is outside. That mixed tree is still
% ineligible for explicit routing. No boundary peer supplies a layout hint.
n = numel(ids); ip = cell(n,1); op = ip; iy = ip; oy = ip; types = strings(n,1);
for k = 1:n
    b = v.blocks(ids(k)); ph = get_param(b,'PortHandles'); types(k) = string(get_param(b,'BlockType'));
    ip{k} = ph.Inport(:); op{k} = ph.Outport(:); top = v.rect(ids(k),2);
    iy{k} = offsets(ip{k},top); oy{k} = offsets(op{k},top);
end
ni = cellfun(@numel,ip); no = cellfun(@numel,op);
inPins = vertcat(ip{:}); outPins = vertcat(op{:});
ti = repelem((1:n).',ni); so = repelem((1:n).',no);
inNumber = (1:numel(ti)).' - repelem(cumsum(ni)-ni,ni);
outNumber = (1:numel(so)).' - repelem(cumsum(no)-no,no);
[hasSource,oi] = ismember(v.src,outPins); e = zeros(numel(inPins),4); used = 0;
for r = reshape(find(hasSource),1,[])
    [ok,ii] = ismember(v.dst{r},inPins); ii = ii(ok); m = numel(ii);
    e(used+(1:m),:) = [repmat(so(oi(r)),m,1),ti(ii),repmat(outNumber(oi(r)),m,1),inNumber(ii)];
    used = used+m;
end
g = struct('edges',e(1:used,:),'ni',ni,'no',no,'iy',{iy},'oy',{oy},'types',types);
end

function dy = offsets(pins,top)
dy = nan(numel(pins),1);
for j = 1:numel(pins)
    p = get_param(pins(j),'Position'); if numel(p)>=2, dy(j) = p(2)-top; end
end
end

function p = autoPlan(g,old,fixed,opts)
p = old; e = g.edges; if isempty(e), return; end
n = size(old,1); component = conncomp(graph(e(:,1),e(:,2),[],n));
wh = old(:,3:4)-old(:,1:2); hGap = option(opts,'HGap',70); vGap = option(opts,'VGap',40);
for c = reshape(unique(component),1,[])
    members = find(component(:)==c); if numel(members)<2, continue; end
    % Physical order of selected blocks breaks ties, not a model name/handle.
    [~,ix] = sortrows(old(members,[2 1])); nodes = members(ix); local = zeros(n,1); local(nodes) = 1:numel(nodes);
    edges = e(local(e(:,1))>0,:); edges(:,1:2) = reshape(local(edges(:,1:2)),[],2);
    xy = simunanju.layout.layeredLayout(numel(nodes),wh(nodes,:),edges,'HGap',hGap,'VGap',vGap, ...
        'NIn',g.ni(nodes),'NOut',g.no(nodes),'InOffset',g.iy(nodes),'OutOffset',g.oy(nodes), ...
        'OrderIterations',option(opts,'OrderIterations',8), ...
        'Stagger',false,'RowOrderSearch',false);
    xy = round(xy);
    anchor = round(median(old(nodes,1:2)-xy,1));
    % Test translations close to the component's own anchor. Obstacles can
    % only reject a guess, never attract the component towards an outside pin.
    shifts = unique([anchor;min(old(nodes,1:2),[],1)-min(xy,[],1); ...
        anchor+[0 -16;0 16;-16 0;16 0;0 -32;0 32;-32 0;32 0]],'rows','stable');
    other = [p(local==0,:);fixed]; best = inf;
    % R2023b may snap a moved block by up to two pixels on the connected-pin
    % grid after set_param. Keep a four-pixel reserve against fixed blocks,
    % earlier components and annotations so the snap cannot create a collision.
    snapClearance = 4;
    for j = 1:size(shifts,1)
        tl = xy+shifts(j,:); test = [tl,tl+wh(nodes,:)];
        dist = sum(abs(tl-old(nodes,1:2)),'all');
        if dist>=best || any(abs(test)>32760,'all'), continue; end
        free = true;
        for k = 1:numel(nodes)
            padded = test(k,:) + [-snapClearance -snapClearance snapClearance snapClearance];
            if any(overlaps(padded,other)), free = false; break; end
        end
        if free, p(nodes,:) = test; best = dist; end
    end
end
end

function value = option(opts,key,fallback)
if isfield(opts,key), value = opts.(key); else, value = fallback; end
end

function p = refinePlan(g,old,fixed,notes)
% Freeze eligibility BEFORE any move. An overlap with a fixed block counts;
% an annotation alone does not license moving a previously clear block.
p = old; n = size(p,1); eligible = false(n,1);
ports = ismember(g.types,["Inport","Outport","InportShadow","EnablePort","TriggerPort", ...
    "ResetPort","ActionPort","PMIOPort","ConnectionPort","EventListener"]);
for k = reshape(find(~ports),1,[])
    eligible(k) = any(overlaps(old(k,:),[old([1:k-1 k+1:n],:);fixed]));
end
ids = find(eligible); [~,order] = sortrows(old(ids,[2 1]),[-1 -2]);
for k = reshape(ids(order),1,[])
    other = [p([1:k-1 k+1:n],:);fixed]; hit = other(overlaps(p(k,:),other),:);
    if isempty(hit), continue; end
    box = p(k,:); z = zeros(size(hit,1),1); gap = 6;
    shifts = unique([z,hit(:,2)-box(4)-gap;z,hit(:,4)-box(2)+gap; ...
        hit(:,1)-box(3)-gap,z;hit(:,3)-box(1)+gap,z],'rows');
    % For equal displacements prefer the nudge that best aligns SELECTED
    % data pins. Outside coordinates above are only rectangle escape bounds.
    shifts(any(abs(shifts)>50,2),:) = []; e = g.edges;
    ii = find((e(:,1)==k | e(:,2)==k) & e(:,1)~=e(:,2)); target = zeros(numel(ii),1);
    for j = 1:numel(ii)
        a = e(ii(j),:); dy = p(a(1),2)+g.oy{a(1)}(a(3))-p(a(2),2)-g.iy{a(2)}(a(4));
        if a(1)==k, dy=-dy; end
        target(j) = dy;
    end
    target = target(isfinite(target)); price = zeros(size(shifts,1),1);
    if ~isempty(target), price = sum(abs(shifts(:,2)-target.'),2); end
    [~,rank] = sortrows([sum(abs(shifts),2),price,abs(shifts(:,1))]);
    for j = rank.'
        test = box+[shifts(j,:) shifts(j,:)];
        if all(abs(test)<=32760) && ~any(overlaps(test,[other;notes])), p(k,:) = test; break; end
    end
end
end

function hit = overlaps(p,r)
hit = all(p(1:2)<r(:,3:4) & p(3:4)>r(:,1:2),2);
end

function edited = routeInside(v)
% Do not send a branch/whole layer to routeLine. Work at actual Points
% tips (not port Position, which can be offset). Test the existing path and
% a few shortest horizontal/vertical/horizontal alternatives in memory.
edited = strings(0,1); if ~any(v.internal), return; end
pieces = cell(numel(v.tree),1);
for k = 1:numel(pieces), pieces{k} = legs(v.points{k},v.tree(k)); end
scene = vertcat(zeros(0,5),pieces{:});
for r = reshape(find(v.internal),1,[])
    s = v.src(r); d = v.dst{r}; if ~isscalar(d), continue; end
    h = get_param(s,'Line');
    if h<=0 || get_param(h,'LineParent')~=-1 || any(get_param(h,'LineChildren')>0), continue; end
    if get_param(d,'Line')~=h || ~strcmpi(get_param(s,'PortType'),'outport') || ~strcmpi(get_param(d,'PortType'),'inport'), continue; end
    sb = get_param(get_param(s,'Parent'),'Handle'); db = get_param(get_param(d,'Parent'),'Handle');
    if sb==db || ~strcmp(get_param(sb,'Orientation'),'right') || ~strcmp(get_param(db,'Orientation'),'right'), continue; end
    old = double(get_param(h,'Points')); if size(old,1)<2, continue; end
    a = old(1,:); b = old(end,:); sp = get_param(s,'Position'); dp = get_param(d,'Position');
    if a(2)~=sp(2) || b(2)~=dp(2) || b(1)-a(1)<20, continue; end
    other = [v.rect(v.blocks~=sb & v.blocks~=db,:);v.noteRect]; foreign = scene(scene(:,5)~=r,:);
    best = shortPath(old,sp,dp,other,foreign);
    if isempty(best), continue; end
    set_param(h,'Points',best);
    h = get_param(s,'Line'); actual = double(get_param(h,'Points'));
    if get_param(d,'Line')~=h || ~isequal(actual([1 end],:),old([1 end],:)) || any(get_param(h,'LineChildren')>0)
        error('simunanju:selection:LineReadback','Net endpoints changed during a Points edit.');
    end
    if ~isequal(actual,old), edited(end+1,1) = v.sourceKeys(r); end %#ok<AGROW>
    scene = [foreign;legs(actual,r)]; % price later proposals against what Simulink actually kept
end
end

function best = shortPath(old,sp,dp,boxes,foreign)
best = []; a = old(1,:); b = old(end,:); dx = b(1)-a(1);
if a(2)==b(2)
    choices = {[a;b]};
else
    x = unique(round([a(1)+dx*[.5 .25 .75],a(1)+10,b(1)-10]),'stable');
    x = x(x>=max(a(1)+6,sp(1)) & x<=min(b(1)-6,dp(1)));
    choices = cell(numel(x),1);
    for j=1:numel(x), choices{j}=[a;x(j) a(2);x(j) b(2);b]; end
end
before = diff(old,1,1); before = before(any(before~=0,2),:);
u=before(1:end-1,:); w=before(2:end,:); bend=nnz(abs(cross2(u,w))>sum(u.*w,2));
diagonal = nnz(all(before~=0,2)); oldLen = sum(hypot(before(:,1),before(:,2)));
[c0,t0] = intersections(old,foreign); bestCost = [];
for j = 1:numel(choices)
    q = choices{j}; bends = size(q,1)-2; if bends>bend || isequal(q,old), continue; end
    clearPath = true;
    for k = 1:size(q,1)-1
        lo=min(q(k,:),q(k+1,:)); hi=max(q(k,:),q(k+1,:));
        if any(all(hi>boxes(:,1:2)-2 & lo<boxes(:,3:4)+2,2)), clearPath=false; break; end
    end
    if ~clearPath, continue; end
    [c,t] = intersections(q,foreign); len = sum(abs(b-a));
    if c>c0 || t>t0 || ~(c<c0 || bends<bend || diagonal>0 || len<oldLen-.5), continue; end
    cost = [c,bends,t];
    if isempty(bestCost) || lexLess(cost,bestCost), best=q; bestCost=cost; end
end
end

function tf = lexLess(a,b)
i=find(a~=b,1); tf=~isempty(i) && a(i)<b(i);
end

function e = legs(p,net)
p = double(p); if size(p,1)<2, e=zeros(0,5); return; end
k = find(any(diff(p,1,1)~=0,2)); e=[p(k,:),p(k+1,:),repmat(net,numel(k),1)];
end

function [count,touch] = intersections(p,s)
% Proper crossings use the metrics' half-pixel end margin. A new shared run
% or T-touch on a foreign net must not masquerade as a removed crossing.
count=0; touch=0; lo=min(s(:,1:2),s(:,3:4)); hi=max(s(:,1:2),s(:,3:4));
for k=1:size(p,1)-1
    a=p(k,:); b=p(k+1,:); v=b-a; if ~any(v), continue; end
    j=find(all(hi>=min(a,b) & lo<=max(a,b),2)); w=s(j,3:4)-s(j,1:2); q=s(j,1:2)-a;
    den=cross2(v,w); parallel=den==0; touch=touch+nnz(parallel & cross2(q,v)==0);
    q=q(~parallel,:); w=w(~parallel,:); den=den(~parallel);
    t=cross2(q,w)./den; u=cross2(q,v)./den; m=.5/hypot(v(1),v(2)); n=.5./hypot(w(:,1),w(:,2));
    proper=t>m & t<1-m & u>n & u<1-n; count=count+nnz(proper);
    touch=touch+nnz(~proper & t>=0 & t<=1 & u>=0 & u<=1);
end
end

function z = cross2(a,b)
z=a(:,1).*b(:,2)-a(:,2).*b(:,1);
end
