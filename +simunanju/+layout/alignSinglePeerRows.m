function moved = alignSinglePeerRows(scope)
%ALIGNSINGLEPEERROWS Put a one-wire block on its peer's port row.
%   A Constant that feeds one input needs no elbow: if the block sits on the
%   destination port's row, the wire is a single horizontal run. The layered
%   solver places sources by barycentre, which can leave one 400 px above its
%   only destination and paint a right-down-right jog. This pass moves only
%   blocks that
%     - have no connected pin on one side and exactly one on the other,
%     - talk to exactly one peer port (no fan-out, no merge),
%     - can move without touching another block,
%   and then re-routes just the affected net. Returns the number moved.
arguments
    scope
end
moved = 0;
blocks = find_system(scope,'SearchDepth',1,'Type','block','Parent',scope);
if isempty(blocks), return; end
rects = zeros(numel(blocks),4);
for k = 1:numel(blocks), rects(k,:) = double(get_param(blocks{k},'Position')); end
shift = zeros(numel(blocks),1);
roots = zeros(0,1);
for k = 1:numel(blocks)
    b = blocks{k};
    try
        bt = get_param(b,'BlockType');
        if any(strcmp(bt,{'Inport','Outport','SubSystem'})), continue; end
        ph = get_param(b,'PortHandles');
        if ~isempty(get_param(b,'MoveFcn')), continue; end
        ins = ph.Inport(:); outs = ph.Outport(:);
        inL = arrayfun(@(p) get_param(p,'Line'), ins);
        outL = arrayfun(@(p) get_param(p,'Line'), outs);
        inL = inL(inL > 0); outL = outL(outL > 0);
        root = 0; dy = 0;
        if isempty(inL) && numel(outL) == 1
            [root,dst] = netPeers(outL(1),'dst');
            if root <= 0 || numel(dst) ~= 1, continue; end
            dy = double(get_param(dst(1),'Position')); dy = dy(2) - portY(outs(1));
        elseif isempty(outL) && numel(inL) == 1
            [root,src] = netPeers(inL(1),'src');
            if root <= 0 || numel(src) ~= 1, continue; end
            dy = portY(src(1)) - double(get_param(ins(1),'Position'))*[0;1];
        else
            continue
        end
    catch
        continue
    end
    if abs(dy) < 1, continue; end
    if shift(k) ~= 0, continue; end
    newRect = rects(k,:) + [0 dy 0 dy];
    if newRect(2) < 1 || newRect(4) > 32000, continue; end
    if overlapsAny(newRect,rects,k,6), continue; end
    shift(k) = dy;
    roots(end+1,1) = root; %#ok<AGROW>
end
for k = 1:numel(blocks)
    if shift(k) == 0, continue; end
    try
        p = rects(k,:) + [0 shift(k) 0 shift(k)];
        set_param(blocks{k},'Position',p);
        moved = moved + 1;
    catch
    end
end
for k = 1:numel(roots)
    try
        Simulink.BlockDiagram.routeLine(roots(k));
    catch
    end
end
end

function y = portY(p)
q = double(get_param(p,'Position')); y = q(2);
end

function [root,peers] = netPeers(line,kind)
% All destination (or source) ports of the line tree that contains `line`.
root = line;
while get_param(root,'LineParent') ~= -1, root = get_param(root,'LineParent'); end
peers = zeros(0,1);
stack = root;
while ~isempty(stack)
    h = stack(1); stack(1) = [];
    if strcmp(kind,'dst')
        d = get_param(h,'DstPortHandle'); d = d(d > 0);
        peers = [peers; d(:)]; %#ok<AGROW>
    end
    ch = get_param(h,'LineChildren'); ch = ch(ch > 0);
    stack = [stack; ch(:)]; %#ok<AGROW>
end
if strcmp(kind,'src')
    s = get_param(root,'SrcPortHandle');
    if isscalar(s) && s > 0, peers = s; end
end
end

function tf = overlapsAny(rect,rects,skip,gap)
tf = false;
for j = 1:size(rects,1)
    if j == skip, continue; end
    o = rects(j,:);
    if rect(1) < o(3)+gap && o(1) < rect(3)+gap && rect(2) < o(4)+gap && o(2) < rect(4)+gap
        tf = true; return
    end
end
end
