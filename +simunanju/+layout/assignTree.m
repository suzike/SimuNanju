function assignTree(h, ks, routes, leafLocal)
%ASSIGNTREE Write per-leaf polylines into one existing Simulink line tree.
%   routes{j} belongs to edge ks(j); leafLocal(j) is its leaf line handle.
%   Simulink line tree: a root's Points end at the BRANCH POINT, not at a
%   destination port; children start at the parent's last point. So each handle
%   gets the shared trunk of the routes in its subtree, extended along the
%   divergence channel so every child branch point lies on this handle, and each
%   child gets the suffix of its own route.
%
%   Shared by the channel router (applyRoutes) and by the in-place write-back
%   (applyLayoutInPlace), so both produce the same tree geometry.

P = routes{1};
for j = 2:numel(ks)
    P = commonPrefix(P, routes{j});
end
if size(P,1) < 2, return; end
xc = P(end,1);
ys = P(end,2);
for j = 1:numel(ks)
    Q = routes{j};
    if size(Q,1) > size(P,1)
        ys = [ys; Q(size(P,1)+1,2)]; %#ok<AGROW>
    end
end
yLo = min(ys); yHi = max(ys);
trunk = P;
if abs(yLo - P(end,2)) > 1e-9, trunk = [trunk; xc, yLo]; end %#ok<AGROW>
if abs(yHi - yLo) > 1e-9, trunk = [trunk; xc, yHi]; end %#ok<AGROW>
set_param(h,'Points',trunk);

children = get_param(h,'LineChildren');
children = children(children > 0);
if isempty(children), return; end
sub = subtreeLeaves(children);
for c = 1:numel(children)
    ch = children(c);
    sel = ismember(leafLocal, sub{c});
    if ~any(sel), continue; end
    % A child must start ON this handle's polyline, not back at the source
    % port: trim each route to its first point after the shared prefix.
    idx = find(sel);
    trimmed = cell(numel(idx),1);
    for j = 1:numel(idx)
        Q = routes{idx(j)};
        np = size(commonPrefix(trunk, Q),1);
        trimmed{j} = Q(np:end,:);
    end
    assignTree(ch, ks(idx), trimmed, leafLocal(idx));
end
end

function sub = subtreeLeaves(children)
sub = cell(numel(children),1);
for c = 1:numel(children)
    acc = children(c); stack = children(c);
    while ~isempty(stack)
        h = stack(1); stack(1) = [];
        ch = get_param(h,'LineChildren'); ch = ch(ch > 0);
        acc = [acc; ch(:)]; %#ok<AGROW>
        stack = [stack; ch(:)]; %#ok<AGROW>
    end
    sub{c} = acc;
end
end

function P = commonPrefix(A, B)
n = min(size(A,1), size(B,1));
k = 0;
for i = 1:n
    if all(abs(A(i,:) - B(i,:)) < 1e-6), k = i; else, break; end
end
P = A(1:max(k,1),:);
end
