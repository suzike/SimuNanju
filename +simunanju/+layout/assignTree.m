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

[P,rest] = commonRoutePrefix(routes);
if size(P,1) < 2
    P = [P(1,:); P(1,:)];
end
set_param(h,'Points',P);

children = get_param(h,'LineChildren');
children = children(children > 0);
if isempty(children), return; end
sub = subtreeLeaves(children);
for c = 1:numel(children)
    ch = children(c);
    sel = ismember(leafLocal, sub{c});
    if ~any(sel), continue; end
    idx = find(sel);
    trimmed = cell(numel(idx),1);
    for j = 1:numel(idx)
        trimmed{j} = rest{idx(j)};
    end
    simunanju.layout.assignTree(ch, ks(idx), trimmed, leafLocal(idx));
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

function [P,rest] = commonRoutePrefix(routes)
% Longest geometric prefix shared by every polyline. Waypoint sets may differ
% on collinear runs (one child turns at x=460 while another continues to 465),
% so comparison uses actual orthogonal segments, not vertex equality.
P = routes{1};
for j = 2:numel(routes)
    P = pairPrefix(P,routes{j});
    if size(P,1) < 2, break; end
end
if size(P,1) < 2
    P = P(1,:);
end
rest = cell(size(routes));
for j = 1:numel(routes)
    rest{j} = trimPrefix(routes{j},P);
end
end

function P = pairPrefix(A,B)
if isempty(A) || isempty(B) || any(abs(A(1,:)-B(1,:)) > 1e-6)
    if isempty(A), P = zeros(0,2); else, P = A(1,:); end
    return;
end
P = A(1,:);
ia = 1; ib = 1;
pa = A(1,:); pb = B(1,:);
while ia < size(A,1) && ib < size(B,1)
    da = direction(A(ia+1,:)-pa);
    db = direction(B(ib+1,:)-pb);
    if isempty(da) || isempty(db)
        if isempty(da), ia = ia+1; pa = A(ia,:); continue; end
        ib = ib+1; pb = B(ib,:); continue;
    end
    if any(abs(da-db) > 1e-9), break; end
    ra = abs(A(ia+1,1)-pa(1)) + abs(A(ia+1,2)-pa(2));
    rb = abs(B(ib+1,1)-pb(1)) + abs(B(ib+1,2)-pb(2));
    step = min(ra,rb);
    if step <= 1e-9
        if ra <= rb, ia = ia+1; pa=A(min(ia,size(A,1)),:); end
        if rb <= ra, ib = ib+1; pb=B(min(ib,size(B,1)),:); end
        continue;
    end
    pa = pa + da*step;
    pb = pb + db*step;
    if isempty(P) || any(abs(P(end,:)-pa) > 1e-6), P(end+1,:) = pa; end %#ok<AGROW>
    if ra <= rb + 1e-9
        ia = ia+1; pa = A(min(ia,size(A,1)),:);
    end
    if rb <= ra + 1e-9
        ib = ib+1; pb = B(min(ib,size(B,1)),:);
    end
end
end

function d = direction(v)
s = sum(abs(v));
if s <= 1e-9, d = []; else, d = v/s; end
end

function Q = trimPrefix(Q,P)
if isempty(P) || size(P,1) < 2
    Q = Q; return;
end
% Locate the end of P as a point at distance sum(abs(diff(P))) along Q.
target = sum(abs(diff(P,1,1)),'all');
if target <= 1e-9, Q = Q; return; end
acc = 0; i = 1; cur = Q(1,:);
while i < size(Q,1)
    nxt = Q(i+1,:); seg = abs(nxt(1)-cur(1)) + abs(nxt(2)-cur(2));
    if acc + seg >= target - 1e-6
        left = max(0,target-acc);
        if seg > 1e-9
            cut = cur + (nxt-cur)*(left/seg);
        else
            cut = nxt;
        end
        rest = Q(i+1:end,:);
        if all(abs(rest(1,:)-cut) <= 1e-6)
            Q = rest;
        else
            Q = [cut; rest];
        end
        if size(Q,1) < 2, Q = [Q;Q]; end
        return;
    end
    acc = acc + seg; cur = nxt; i = i+1;
end
Q = [Q(end,:); Q(end,:)];
end
