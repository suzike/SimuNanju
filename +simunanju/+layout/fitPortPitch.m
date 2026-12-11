function report = fitPortPitch(scope, opts)
%FITPORTPITCH Resize a block so its ports can land on the rows its wires need.
%   Simulink places the n ports of one side at y0 + h*k/(n+1). A 30px block
%   with three inputs therefore spaces them 7.5px apart: a wire arriving at any
%   other row has to jog twice, and that vertical jog cuts every other net in
%   the same channel gap. Height is a free parameter - pitch = h/(n+1) - so the
%   mismatch can be REMOVED instead of merely shifted by a few pixels.
%
%   For each block the target row of a connected port is the current row of the
%   port it is wired to. (y0,h) is fitted by least absolute deviation over a
%   set of pitches and accepted only when the total |dy| over the connected
%   ports strictly falls, the width is unchanged, the new rectangle keeps
%   Clearance, and the height stays within MaxHeight.
%
%   report.resized   blocks whose height changed
%   report.before/after  total |dy| over connected ports, before and after

arguments
    scope
    opts.Clearance (1,1) double {mustBeReal,mustBeFinite,mustBeNonnegative} = 8
    opts.MaxHeight (1,1) double {mustBeReal,mustBeFinite,mustBePositive} = 240
    opts.Pitches (1,:) double = 8:2:60
end

report = struct('resized',0,'before',0,'after',0,'blocks',{{}});
g = simunanju.layout.buildGraph(scope);
n = numel(g.blocks);
if n == 0 || isempty(g.edges), return; end
pos = cell2mat(cellfun(@(p) get_param(p,'Position'), g.blocks(:), 'UniformOutput', false));
pos = pos(:,1:4);
sizes = pos(:,3:4) - pos(:,1:2);

% Absolute row of every port, kept per side so the index base is never mixed.
rowIn = cell(n,1); rowOut = cell(n,1);
for v = 1:n
    ph = get_param(g.blocks{v},'PortHandles');
    rowIn{v} = nan(numel(ph.Inport),1);
    rowOut{v} = nan(numel(ph.Outport),1);
    for k = 1:numel(ph.Inport)
        if ph.Inport(k) == -1, continue; end
        pt = get_param(ph.Inport(k),'Position');
        rowIn{v}(k) = pt(2);
    end
    for k = 1:numel(ph.Outport)
        if ph.Outport(k) == -1, continue; end
        pt = get_param(ph.Outport(k),'Position');
        rowOut{v}(k) = pt(2);
    end
end

% Target row per port = the row of the port across the wire.
wantIn = cell(n,1); wantOut = cell(n,1);
for v = 1:n
    wantIn{v} = nan(g.nIn(v),1);
    wantOut{v} = nan(g.nOut(v),1);
end
for k = 1:size(g.edges,1)
    a = g.edges(k,1); b = g.edges(k,2); ju = g.edges(k,3); iv = g.edges(k,4);
    if ju <= numel(rowOut{a}) && iv <= numel(rowIn{b}) && ...
            isfinite(rowOut{a}(ju)) && isfinite(rowIn{b}(iv))
        if ~isfinite(wantOut{a}(ju)), wantOut{a}(ju) = rowIn{b}(iv); end
        if ~isfinite(wantIn{b}(iv)), wantIn{b}(iv) = rowOut{a}(ju); end
    end
end

KINDS = cellstr(simunanju.layout.resizableTypes());
for v = 1:n
    type = get_param(g.blocks{v},'BlockType');
    if any(strcmp(type,{'Inport','Outport'})), continue; end
    if ~any(strcmp(type,KINDS)), continue; end
    try
        if strcmp(get_param(g.blocks{v},'Orientation'),'left'), continue; end
        % A masked or library-linked block may be resized like any other
        % block, but only when nothing lives inside it in this diagram.
        if strcmp(get_param(g.blocks{v},'Mask'),'on') || ...
                ~strcmp(get_param(g.blocks{v},'StaticLinkStatus'),'none')
            if simunanju.layout.hasModelContent(g.blocks{v}), continue; end
        end
    catch
        continue
    end

    % Current mismatch, per side, using that side's own index base.
    cur = 0; gains = 0;
    for side = 1:2
        if side == 1
            np = g.nIn(v); want = wantIn{v}; here = rowIn{v};
        else
            np = g.nOut(v); want = wantOut{v}; here = rowOut{v};
        end
        if np < 2 || numel(here) < np, continue; end
        used = find(isfinite(want) & isfinite(here));
        if numel(used) < 2, continue; end
        cur = cur + sum(abs(here(used) - want(used)));
        gains = gains + 1;
    end
    if gains == 0 || cur <= 0, continue; end

    bestH = sizes(v,2); bestY = pos(v,2); bestCost = inf;
    for side = 1:2
        if side == 1
            np = g.nIn(v); want = wantIn{v};
        else
            np = g.nOut(v); want = wantOut{v};
        end
        if np < 2, continue; end
        used = find(isfinite(want));
        if numel(used) < 2, continue; end
        for pitch = opts.Pitches
            h = pitch*(np+1);
            if h > opts.MaxHeight, break; end
            rows = h*(1:np).'/(np+1);
            y0 = median(want(used) - rows(used));
            cost = sum(abs(y0 + rows(used) - want(used)));
            % Pitches ascend, so "strictly better" keeps the SMALLEST height
            % that reaches the best fit - do not bloat a block for nothing.
            if cost < bestCost - 0.5
                bestCost = cost; bestH = h; bestY = y0;
            end
        end
    end
    if ~isfinite(bestCost) || abs(bestH - sizes(v,2)) < 1, continue; end
    if bestCost >= cur - 0.5, continue; end
    rect = [pos(v,1), bestY, pos(v,1)+sizes(v,1), bestY+bestH];
    if rect(2) < 1 || rect(4) > 32760, continue; end
    if ~clearOf(rect, pos, sizes, v, opts.Clearance), continue; end
    try
        set_param(g.blocks{v},'Position',round(rect));
    catch
        continue
    end
    actual = double(get_param(g.blocks{v},'Position'));
    if abs((actual(4)-actual(2)) - bestH) > 2 || abs((actual(3)-actual(1)) - sizes(v,1)) > 2
        try, set_param(g.blocks{v},'Position',[pos(v,1), pos(v,2), pos(v,1)+sizes(v,1), pos(v,2)+sizes(v,2)]); catch, end
        continue
    end
    report.resized = report.resized + 1;
    report.blocks{end+1,1} = g.blocks{v};
    report.before = report.before + cur;
    report.after = report.after + bestCost;
    pos(v,:) = actual;
    sizes(v,:) = actual(3:4) - actual(1:2);
end
end

function tf = clearOf(rect, pos, sizes, skip, gap)
tf = true;
for j = 1:size(pos,1)
    if j == skip, continue; end
    o = [pos(j,1), pos(j,2), pos(j,1)+sizes(j,1), pos(j,2)+sizes(j,2)];
    if rect(1) < o(3)+gap && o(1) < rect(3)+gap && rect(2) < o(4)+gap && o(2) < rect(4)+gap
        tf = false; return
    end
end
end

