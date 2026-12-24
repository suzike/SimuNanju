function [y,count] = alignRowComponents(y,orderN,szN,gapN,layer, ...
    fsrc,fdst,chains,outY,inY,n)
%ALIGNROWCOMPONENTS Translate straight chains to align with collector ports.
% A single-node move often breaks one straight edge to straighten another.
% Nodes already joined by zero-bend edges form a rigid vertical component;
% translating the entire component preserves those straight runs while
% removing a boundary dogleg. Moves are accepted only when the total bent
% edge count strictly falls and layer order/gaps stay feasible.
if n < 2 || isempty(fsrc), count = 0; return; end
short = find(cellfun(@numel,chains) == 2);
if isempty(short), count = 0; return; end
u = fsrc(short); v = fdst(short);
desired = outY(short) - inY(short);
baseLo = min(y(1:n));
baseHi = max(y(1:n)+szN(1:n,2));
spanSlack = 12;
count = 0;
for pass = 1:8
    moved = 0;
    err = (y(v)-y(u)) - desired;
    aligned = abs(err) <= 0.5;
    parent = (1:n)';
    for e = reshape(find(aligned),1,[])
        parent = unite(parent,u(e),v(e));
    end
    roots = zeros(n,1);
    for k = 1:n, roots(k) = findRoot(parent,k); end
    groups = unique(roots,'stable');
    for g = reshape(groups,1,[])
        comp = find(roots == g);
        if isempty(comp), continue; end
        lo = -inf; hi = inf;
        for k = reshape(comp,1,[])
            nodes = orderN{layer(k)};
            i = find(nodes == k,1);
            if isempty(i), continue; end
            if i > 1
                p = nodes(i-1);
                lo = max(lo,y(p)+szN(p,2)+gapN(p)-y(k));
            end
            if i < numel(nodes)
                q = nodes(i+1);
                hi = min(hi,y(q)-szN(k,2)-gapN(k)-y(k));
            end
        end
        minTop = min(y(comp));
        maxBot = max(y(comp)+szN(comp,2));
        lo = max(lo,baseLo - spanSlack - minTop);
        hi = min(hi,baseHi + spanSlack - maxBot);

        inComp = false(n,1); inComp(comp) = true;
        eU = inComp(u); eV = inComp(v);
        incident = find(xor(eU,eV));
        if isempty(incident), continue; end
        curBent = nnz(abs(err(incident)) > 0.5);
        if curBent == 0, continue; end
        curErr = sum(abs(err(incident)));
        candidate = zeros(0,1);
        for e = reshape(incident,1,[])
            if eV(e)
                d = -err(e);
            else
                d = err(e);
            end
            if abs(d) > 0.5 && d >= lo - 1e-9 && d <= hi + 1e-9
                candidate(end+1,1) = d; %#ok<AGROW>
            end
        end
        if isempty(candidate), continue; end
        best = 0; bestBent = curBent; bestErr = curErr;
        for d = reshape(candidate,1,[])
            shifted = y(comp) + d;
            if any(shifted < baseLo - spanSlack - 1e-9) || ...
                    any(shifted + szN(comp,2) > baseHi + spanSlack + 1e-9)
                continue;
            end
            ne = err(incident);
            moveV = eV(incident);
            ne(moveV) = ne(moveV) + d;
            ne(~moveV) = ne(~moveV) - d;
            nb = nnz(abs(ne) > 0.5);
            nerr = sum(abs(ne));
            if nb < bestBent || (nb == bestBent && nerr < bestErr - 1e-9) ...
                    || (nb == bestBent && abs(nerr-bestErr) <= 1e-9 && abs(d) < abs(best))
                bestBent = nb; bestErr = nerr; best = d;
            end
        end
        if best ~= 0
            y(comp) = y(comp) + best;
            moved = moved + 1;
            count = count + 1;
        end
    end
    if moved == 0, break; end
end
end

function p = unite(p,a,b)
ra = findRoot(p,a); rb = findRoot(p,b);
if ra ~= rb, p(rb) = ra; end
end

function r = findRoot(p,k)
r = k;
while p(r) ~= r
    r = p(r);
end
end
