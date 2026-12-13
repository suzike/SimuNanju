function hg = labelAllowance(g)
%LABELALLOWANCE Minimum column gap so block names fit between columns.
%   Names are drawn centred under a block and overflow the rectangle. Passing
%   this into the solve (instead of shifting columns afterwards) keeps the
%   channel routes consistent with the coordinates they were built for.
%   Masked and library-linked blocks also draw long ID text inside the icon, so
%   their allowance has a floor.
arguments
    g
end
hg = 0;
for k = 1:numel(g.blocks)
    name = g.blocks{k}; slash = find(name == '/',1,'last');
    if ~isempty(slash), name = name(slash+1:end); end
    w = 0;
    for j = 1:numel(name)
        if double(name(j)) > 127, w = w + 9.5; else, w = w + 5.8; end
    end
    try
        if strcmp(get_param(g.blocks{k},'Mask'),'on') || ...
                ~strcmp(get_param(g.blocks{k},'StaticLinkStatus'),'none')
            w = max(w,175);
        end
    catch
    end
    hg = max(hg,w);
end
hg = min(220, hg + 12);
end
