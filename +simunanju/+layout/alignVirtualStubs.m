function moved = alignVirtualStubs(scope)
%ALIGNVIRTUALSTUBS Put From/Goto stubs next to the block they serve.
%   A From block is a feed point, not a diagram source: the human layout keeps
%   it immediately left of its consumer, at the consumer's port row. The layered
%   solver has no such notion and stacks every From in layer 0 (and every Goto
%   after the last layer), which stretches the canvas and turns every tagged
%   signal into a long multi-bend wire.
%
%   Only stubs with exactly one connected pin and exactly one peer port are
%   moved; the new rectangle must not touch another block. Returns the number
%   moved. Callers must re-route the affected nets.
arguments
    scope
end
moved = 0;
blocks = find_system(scope,'SearchDepth',1,'Type','block','Parent',scope);
if isempty(blocks), return; end
rects = zeros(numel(blocks),4);
for k = 1:numel(blocks), rects(k,:) = double(get_param(blocks{k},'Position')); end
plan = zeros(numel(blocks),4);
roots = zeros(0,1);
for k = 1:numel(blocks)
    b = blocks{k};
    try
        bt = get_param(b,'BlockType');
        if ~any(strcmp(bt,{'From','Goto'})), continue; end
        ph = get_param(b,'PortHandles');
        if ~isempty(get_param(b,'MoveFcn')), continue; end
        if strcmp(bt,'From')
            pins = ph.Outport(:); kind = 'dst';
        else
            pins = ph.Inport(:); kind = 'src';
        end
        connected = pins(pins > 0);
        connected = connected(arrayfun(@(p) get_param(p,'Line') > 0, connected));
        if numel(connected) ~= 1, continue; end
        [root,peers] = netPeers(get_param(connected(1),'Line'),kind);
        if root <= 0 || numel(peers) ~= 1, continue; end
        peerBlock = char(get_param(peers(1),'Parent'));
        if ~startsWith(peerBlock,[char(scope) '/']) || strcmp(peerBlock,b), continue; end
        peer = double(get_param(peerBlock,'Position'));
        p = rects(k,:); w = p(3)-p(1); h = p(4)-p(2);
        peerPort = double(get_param(peers(1),'Position'));
        if strcmp(bt,'From')
            x = peer(1) - w - 30;
        else
            x = peer(3) + 30;
        end
        y = peerPort(2) - h/2;
        r = round([x y x+w y+h]);
        if r(1) < 1 || r(2) < 1 || r(4) > 32000, continue; end
        if overlapsAny(r,rects,k,8), continue; end
    catch
        continue
    end
    % Commit the rectangle immediately: two stubs planned from the old geometry
    % can otherwise be moved into each other's new place.
    rects(k,:) = r;
    plan(k,:) = r;
    roots(end+1,1) = root; %#ok<AGROW>
end
for k = 1:numel(blocks)
    if plan(k,3) == 0, continue; end
    try
        set_param(blocks{k},'Position',plan(k,:));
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

function [root,peers] = netPeers(line,kind)
root = line;
while get_param(root,'LineParent') ~= -1, root = get_param(root,'LineParent'); end
peers = zeros(0,1);
if strcmp(kind,'src')
    s = get_param(root,'SrcPortHandle');
    if isscalar(s) && s > 0, peers = s; end
    return
end
stack = root;
while ~isempty(stack)
    h = stack(1); stack(1) = [];
    d = get_param(h,'DstPortHandle'); d = d(d > 0);
    peers = [peers; d(:)]; %#ok<AGROW>
    ch = get_param(h,'LineChildren'); ch = ch(ch > 0);
    stack = [stack; ch(:)]; %#ok<AGROW>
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
