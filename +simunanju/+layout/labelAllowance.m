function hg = labelAllowance(g)
%LABELALLOWANCE Minimum column gap so block names fit between columns.
%   Names are drawn centred under a block and overflow the rectangle. Passing
%   this into the solve (instead of shifting columns afterwards) keeps the
%   channel routes consistent with the coordinates they were built for.
%   Only visible names consume inter-column space. Mask glyphs and linked
%   block internals are clipped inside the icon and do not justify a global
%   column gap.
arguments
    g
end
hg = 0;
for k = 1:numel(g.blocks)
    try
        if ~strcmp(get_param(g.blocks{k},'ShowName'),'on')
            continue
        end
    catch
    end
    name = g.blocks{k}; slash = find(name == '/',1,'last');
    if ~isempty(slash), name = name(slash+1:end); end
    lines = strsplit(strrep(name, sprintf('\r'), ''), newline);
    lineWidth = zeros(1, numel(lines));
    for i = 1:numel(lines)
        for j = 1:numel(lines{i})
            if double(lines{i}(j)) > 127
                lineWidth(i) = lineWidth(i) + 9.5;
            else
                lineWidth(i) = lineWidth(i) + 5.8;
            end
        end
    end
    w = max([0 lineWidth]);
    % Captions are centred below each block, so only text wider than the
    % block icon overhangs into the neighbouring column. A wide container
    % with a long name does not force every column gap in the diagram to
    % its full caption width.
    bw = g.sz(k,1);
    hg = max(hg,max(0,w-bw) + 12);
end
hg = min(90, hg);
end
