function G = withPortBlocks(g)
%WITHPORTBLOCKS Add direct Inport/Outport blocks to a layout graph.
%   The returned graph keeps the core block order and appends the port blocks.
%   Boundary connections then participate in cycle breaking, layering, port
%   row alignment and orthogonal routing like any other edge.

core = g.blocks(:);
ports = g.portBlocks(:);
nCore = numel(core);
nPort = numel(ports);
allBlocks = [core; ports];

G = g;
G.blocks = allBlocks;
G.portBlocks = ports;
G.portInfo = g.portInfo;
G.layoutIncludesPorts = true;
G.sz = [g.sz; zeros(nPort,2)];
G.nIn = [g.nIn; zeros(nPort,1)];
G.nOut = [g.nOut; zeros(nPort,1)];
G.inOffset = [g.inOffset; repmat({zeros(0,1)},nPort,1)];
G.outOffset = [g.outOffset; repmat({zeros(0,1)},nPort,1)];
if isfield(g,'inPoint') && isfield(g,'outPoint') && ...
        isfield(g,'inSide') && isfield(g,'outSide')
    G.inPoint = [g.inPoint; repmat({zeros(0,2)},nPort,1)];
    G.outPoint = [g.outPoint; repmat({zeros(0,2)},nPort,1)];
    G.inSide = [g.inSide; repmat({zeros(0,1)},nPort,1)];
    G.outSide = [g.outSide; repmat({zeros(0,1)},nPort,1)];
else
    G.inPoint = cell(nCore,1); G.outPoint = cell(nCore,1);
    G.inSide = cell(nCore,1); G.outSide = cell(nCore,1);
    for k = 1:nCore
        G.inPoint{k} = [zeros(numel(g.inOffset{k}),1), g.inOffset{k}(:)];
        G.outPoint{k} = [g.sz(k,1)*ones(numel(g.outOffset{k}),1), g.outOffset{k}(:)];
        G.inSide{k} = ones(numel(g.inOffset{k}),1);
        G.outSide{k} = 2*ones(numel(g.outOffset{k}),1);
    end
    G.inPoint = [G.inPoint; repmat({zeros(0,2)},nPort,1)];
    G.outPoint = [G.outPoint; repmat({zeros(0,2)},nPort,1)];
    G.inSide = [G.inSide; repmat({zeros(0,1)},nPort,1)];
    G.outSide = [G.outSide; repmat({zeros(0,1)},nPort,1)];
end
if isfield(g,'layoutEdges')
    G.layoutNIn = [g.layoutNIn; zeros(nPort,1)];
    G.layoutInOffset = [g.layoutInOffset; repmat({zeros(0,1)},nPort,1)];
    G.layoutInPoint = [g.layoutInPoint; repmat({zeros(0,2)},nPort,1)];
    G.layoutInSide = [g.layoutInSide; repmat({zeros(0,1)},nPort,1)];
else
    G.layoutNIn = G.nIn;
    G.layoutInOffset = G.inOffset;
    G.layoutInPoint = G.inPoint;
    G.layoutInSide = G.inSide;
end
if isfield(g,'auxEdges'), G.auxEdges = g.auxEdges; else, G.auxEdges = zeros(0,4); end

map = containers.Map('KeyType','char','ValueType','double');
for k = 1:nCore
    map(core{k}) = k;
end
for k = 1:nPort
    map(ports{k}) = nCore + k;
end

inPortNodes = zeros(0,1);
inPortOrder = zeros(0,1);
for k = 1:nPort
    node = nCore + k;
    pos = double(get_param(ports{k},'Position'));
    G.sz(node,:) = pos(3:4) - pos(1:2);
    ph = get_param(ports{k},'PortHandles');
    G.nIn(node) = numel(ph.Inport);
    G.nOut(node) = numel(ph.Outport);
    G.inOffset{node} = offsets(ph.Inport,pos(2));
    G.outOffset{node} = offsets(ph.Outport,pos(2));
    [G.inPoint{node},G.inSide{node}] = simunanju.layout.portGeometry(ph.Inport,pos);
    [G.outPoint{node},G.outSide{node}] = simunanju.layout.portGeometry(ph.Outport,pos);
    G.layoutNIn(node) = G.nIn(node);
    G.layoutInOffset{node} = G.inOffset{node};
    G.layoutInPoint{node} = G.inPoint{node};
    G.layoutInSide{node} = G.inSide{node};
    a = g.portInfo{k};
    if strcmp(a.kind,'Inport')
        inPortNodes(end+1,1) = node; %#ok<AGROW>
        inPortOrder(end+1,1) = a.port; %#ok<AGROW>
    end
end

edges = g.edges;
for k = 1:nPort
    a = g.portInfo{k};
    node = nCore + k;
    for j = 1:numel(a.peers)
        peer = a.peers{j};
        portNo = a.peerPorts(j);
        if ~isKey(map,peer) || ~isfinite(portNo) || portNo < 1
            continue
        end
        p = map(peer);
        if strcmp(a.kind,'Inport')
            if p ~= node
                edges(end+1,:) = [node, p, 1, portNo]; %#ok<AGROW>
            end
        elseif p ~= node
            edges(end+1,:) = [p, node, portNo, 1]; %#ok<AGROW>
        end
    end
end
if ~isempty(edges)
    [~,first] = unique(edges,'rows','first');
    G.edges = edges(sort(first),:);
else
    G.edges = zeros(0,4);
end
G.layoutEdges = [G.edges; G.auxEdges];

[~,order] = sort(inPortOrder);
G.rootNodes = unique([inPortNodes(order); g.rootNodes(:)],'stable');
end

function dy = offsets(handles,top)
dy = nan(numel(handles),1);
for k = 1:numel(handles)
    if handles(k) == -1, continue; end
    p = double(get_param(handles(k),'Position'));
    if numel(p) >= 2 && isfinite(p(2))
        dy(k) = p(2) - top;
    end
end
end
