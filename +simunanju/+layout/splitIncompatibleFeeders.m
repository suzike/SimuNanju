function [layer, moved] = splitIncompatibleFeeders(layer, src, dst, back, ...
    outY, inY, sz, vGap)
%SPLITINCOMPATIBLEFEEDERS Separate straight-chain constraints that cannot
% coexist in one layer because their blocks cannot overlap vertically.
layer = layer(:);
m = numel(src);
moved = 0;
for iter = 1:numel(layer)
    conflict = false;
    moveNode = 0;
    targetLayer = 0;
    for v = 1:numel(layer)
        incoming = find(~back(:) & dst(:) == v);
        if numel(incoming) < 2, continue; end
        key = [src(incoming), round((inY(incoming)-outY(incoming))*1000)];
        [~,first] = unique(key(:,1),'stable');
        incoming = incoming(first);
        incoming = incoming(layer(src(incoming)) == layer(src(incoming(1))));
        if numel(incoming) < 2, continue; end
        for a = 1:numel(incoming)-1
            u = src(incoming(a)); deltaU = inY(incoming(a)) - outY(incoming(a));
            hu = sz(u,2);
            for b = a+1:numel(incoming)
                w = src(incoming(b)); deltaW = inY(incoming(b)) - outY(incoming(b));
                if u == w || layer(u) ~= layer(w), continue; end
                d = deltaW - deltaU;
                if d >= hu + vGap || -d >= sz(w,2) + vGap
                    continue;
                end
                cand = min(u,w);
                newLayer = layer(v);
                hasPred = ~isempty(find(~back & dst == cand,1));
                if hasPred, continue; end
                conflict = true; moveNode = cand; targetLayer = newLayer;
                break;
            end
            if conflict, break; end
        end
        if conflict, break; end
    end
    if ~conflict, break; end
    shiftMask = layer >= targetLayer;
    layer(shiftMask) = layer(shiftMask) + 1;
    layer(moveNode) = targetLayer;
    moved = moved + 1;
end
end
