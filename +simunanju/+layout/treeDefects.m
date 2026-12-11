function n = treeDefects(root, BP)
%TREEDEFECTS Diagonals and block-piercing segments over one line tree.
%   n = treeDefects(root, BP) counts segments that are not axis-aligned and
%   segments that intersect any rectangle in BP (an N-by-4 block Position
%   matrix). The channel router uses it as an absolute check, never as a
%   comparison against the auto-router: a route with a defect is rolled back.

n = 0;
stack = root;
while ~isempty(stack)
    h = stack(1); stack(1) = [];
    Q = get_param(h,'Points');
    if size(Q,1) >= 2
        d = diff(Q,1,1);
        n = n + nnz(all(abs(d) > 0.5, 2));
        if ~isempty(BP)
            for b = 1:size(BP,1)
                lo = BP(b,1:2)+0.5; hi = BP(b,3:4)-0.5;
                if any(lo >= hi), continue; end
                for s = 1:size(d,1)
                    if d(s,1) == 0 || d(s,2) == 0
                        l = min(Q(s,:),Q(s+1,:)); u = max(Q(s,:),Q(s+1,:));
                        if all(u > lo & l < hi), n = n + 1; end
                    else
                        t1 = (lo-Q(s,:))./d(s,:); t2 = (hi-Q(s,:))./d(s,:);
                        en = max(0,max(min(t1,t2))); lv = min(1,min(max(t1,t2)));
                        if en < lv, n = n + 1; end
                    end
                end
            end
        end
    end
    ch = get_param(h,'LineChildren'); ch = ch(ch > 0);
    stack = [stack; ch(:)]; %#ok<AGROW>
end
end
