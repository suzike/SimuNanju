function [guard,view] = selectionGuard(scope,relativeNames)
%SELECTIONGUARD Comparable geometry OUTSIDE a selection, in one editor layer.
%   isequaln(selectionGuard(A,names),selectionGuard(B,names)) works across
%   renamed/reopened models. Names are exact direct-child path suffixes;
%   e.g. a literal slash in a block name stays doubled. Never split on '/'.
%   An empty name vector protects the whole layer. Enumeration order, line
%   names (often empty or duplicated), SIDs and handles are NOT identities.
%
%   A net is independent only if its driver AND every sink are outside.
%   Preserve every vertex of every segment in such a net. Additionally guard
%   outside-only limbs of mixed trees with a fixed driver. If moving a pin
%   also shifts one of these limbs' junctions, the caller can reject the
%   candidate rather than silently relaxing the guard. Common trunks and
%   nets with a moving driver are not promised byte-for-byte immobility.
%
%   The optional second output is transient (live handles for selectedLayout).
%   Compare only the FIRST output. No selection, model or editor state is set.
scope = getfullname(get_param(scope,'Handle'));
search = {'SearchDepth',1,'FindAll','on','FollowLinks','off','LookUnderMasks','none', ...
    'LookInsideSubsystemReference','off','IncludeCommented','on','MatchFilter',@Simulink.match.allVariants};
blocks = find_system(scope,search{:},'Type','block','Parent',scope); blocks = blocks(:);
paths = cell(numel(blocks),1);
for k = 1:numel(blocks), paths{k} = getfullname(blocks(k)); end
[rel,order] = sort(string(cellfun(@(p) p(numel(scope)+2:end),paths,'UniformOutput',false)));
blocks = blocks(order); paths = string(paths(order)); rel = rel(:);
if ~(isstring(relativeNames) || (ischar(relativeNames) && isrow(relativeNames)) || iscellstr(relativeNames))
    error('simunanju:selection:Names','Expected direct-child relative path names, not handles.');
end
wanted = string(relativeNames);
if (~isempty(wanted) && ~isvector(wanted)) || any(ismissing(wanted(:))) || ...
        any(strlength(wanted(:)) == 0) || ~all(ismember(wanted(:),rel))
    error('simunanju:selection:Names','Every name must exactly match a direct child of %s.',scope);
end
selected = ismember(rel,wanted(:)); r = values(blocks,'Position');
rect = double(vertcat(zeros(0,4),r{:}));
guard.selection = rel(selected); guard.blockNames = rel(~selected); guard.positions = rect(~selected,:);

notes = find_system(scope,search{:},'Type','annotation');
labels = strings(numel(notes),1); noteRect = zeros(0,4);
for k = 1:numel(notes)
    a = get_param(notes(k),'Object'); p = double(a.Position(:).');
    labels(k) = string(jsonencode({a.Text,p}));
    if numel(p) == 4 && all(p(3:4)>p(1:2)), noteRect(end+1,:) = p; end %#ok<AGROW>
end
guard.annotations = sort(labels);

% 'Lines' lists the roots at THIS level. LineChildren, not endpoint count,
% enumerates the individual polylines, including zero-length junction stubs.
r = get_param(scope,'Lines'); h = zeros(0,1);
if ~isempty(r), h = reshape([r.Handle],[],1); end
nr = numel(h); tree = (1:nr).'; first = 1;
while first <= numel(h)
    last = numel(h); ii = (first:last).'; kids = values(h(ii),'LineChildren');
    for k = 1:numel(kids), v = kids{k}(:); kids{k} = v(v>0); end
    h = [h;vertcat(kids{:})];
    tree = [tree;repelem(tree(ii),cellfun(@numel,kids))];
    first = last+1;
end
src = values(h(1:nr),'SrcPortHandle'); dst = values(h,'DstPortHandle');
if any(~cellfun(@isscalar,src)) || any(cellfun(@isempty,dst))
    error('simunanju:selection:Endpoint','Cannot establish ownership of a dangling signal.');
end
src = reshape(cell2mat(src),[],1); dst = cellfun(@(v) v(:),dst,'UniformOutput',false);
allDst = vertcat(zeros(0,1),dst{:}); pins = unique([src;allDst]);
if any(~isfinite(pins) | pins<=0), error('simunanju:selection:Endpoint','Unresolved signal endpoint.'); end
[found,owner] = ismember(string(values(pins,'Parent')),paths);
if ~all(found), error('simunanju:selection:Endpoint','Signal endpoint outside the direct-child set.'); end
kind = values(pins,'PortType'); number = values(pins,'PortNumber'); keys = strings(numel(pins),1);
for k = 1:numel(pins), keys(k) = string(jsonencode({char(rel(owner(k))),kind{k},number{k}})); end
[~,s] = ismember(src,pins); [~,d] = ismember(allDst,pins);
bySegment = mat2cell(d,cellfun(@numel,dst),1);
anyIn = false(numel(h),1); allIn = anyIn;
for k = 1:numel(h)
    inside = selected(owner(bySegment{k})); anyIn(k) = any(inside); allIn(k) = all(inside);
end
sourceIn = selected(owner(s)); internal = sourceIn & allIn(1:nr);
independent = ~sourceIn & ~anyIn(1:nr); boundary = ~internal & ~independent;
fixedLimb = boundary(tree) & ~sourceIn(tree) & ~anyIn;
points = values(h,'Points'); records = strings(numel(h),1);
keep = independent(tree) | fixedLimb;
if nargout > 1, keep = keep | boundary(tree); end
for k = reshape(find(keep),1,[])
    targets = cellstr(sort(keys(bySegment{k})));   % duplicate labels cannot alias two pins
    records(k) = string(jsonencode({char(keys(s(tree(k)))),targets,points{k}}));
end
guard.independentSegments = sort(records(independent(tree)));
guard.fixedLimbs = sort(records(fixedLimb));
if nargout > 1
    view = struct('blocks',blocks,'names',rel,'selected',selected,'rect',rect,'noteRect',noteRect, ...
        'src',src,'dst',{dst(1:nr)},'internal',internal,'boundary',boundary, ...
        'mixedSinks',anyIn(1:nr) & ~allIn(1:nr),'sourceKeys',keys(s), ...
        'lines',h,'tree',tree,'points',{points},'boundarySegments',sort(records(boundary(tree))));
end
end

function v = values(h,param)
v = cell(0,1); if isempty(h), return; end
v = get_param(h(:),param); if ~iscell(v), v = {v}; end
v = v(:);
end
