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
            % A sub-pixel slant is drawing noise, not a diagonal: Simulink
            % rounds block positions but port anchors may stay fractional, and
            % applyRoutes snaps the two ends independently. Classifying such a
            % segment as oblique made a clean vertical run "pierce" blocks and
            % rolled the whole tree back to the auto-router.
            vrt = abs(d(:,1)) <= 0.5;
            hrz = abs(d(:,2)) <= 0.5;
            axisAligned = vrt | hrz;
            for b = 1:size(BP,1)
                lo = BP(b,1:2)+0.5; hi = BP(b,3:4)-0.5;
                if any(lo >= hi), continue; end
                l = min(Q(1:end-1,:),Q(2:end,:));
                u = max(Q(1:end-1,:),Q(2:end,:));
                hit = axisAligned & all(u > lo & l < hi, 2);
                j = find(~axisAligned)';
                if ~isempty(j)
                    t1 = (lo-Q(j,:))./d(j,:); t2 = (hi-Q(j,:))./d(j,:);
                    en = max(0,max(min(t1,t2),[],2)); lv = min(1,min(max(t1,t2),[],2));
                    hit(j) = en < lv;
                end
                n = n + nnz(hit);
            end
        end
    end
    ch = get_param(h,'LineChildren'); ch = ch(ch > 0);
    stack = [stack; ch(:)]; %#ok<AGROW>
end
end
