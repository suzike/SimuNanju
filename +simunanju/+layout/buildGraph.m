function G = buildGraph(sys)
%BUILDGRAPH  从子系统提取"块图"：块尺寸、连接边、端口块清单。
%
%   G.blocks    核心块（不含 Inport/Outport）的完整路径，cell
%   G.sz        n×2 [宽 高]
%   G.edges     m×4 [源块 目标块 源出端口 目标入端口]，均为 1 基
%   G.inOffset/G.outOffset  n×1 cell；端口 j 的 y 减块顶 y（像素）
%   G.rootNodes 由 Inport 直接驱动的全部核心块索引，按外部端口号优先
%   G.portBlocks 端口块路径，cell
%   G.portInfo  保留 kind/port/peer/peerPort；peers/peerPorts 列出全部对端
%
%   只读取模型，不修改。

scope = getfullname(sys);
allB = find_system(scope, 'SearchDepth', 1, 'LookUnderMasks', 'all', ...
                   'FollowLinks', 'on', 'Type', 'Block', 'Parent', scope);
allB = allB(:);    % Parent 精确匹配：不含子系统自身，也不含孙块

isPort = false(numel(allB), 1);
inputNumber = containers.Map('KeyType', 'char', 'ValueType', 'double');
for k = 1:numel(allB)
    bt = get_param(allB{k}, 'BlockType');
    isPort(k) = any(strcmp(bt, {'Inport', 'Outport'}));
    if strcmp(bt, 'Inport')
        inputNumber(allB{k}) = str2double(get_param(allB{k}, 'Port'));
    end
end

core = allB(~isPort);
n = numel(core);

% ---- 连通性表：outport 驱动关系 ----
pc = cell(n, 1);
for k = 1:n
    pc{k} = get_param(core{k}, 'PortConnectivity');
end

% 路径 -> 索引
map = containers.Map('KeyType', 'char', 'ValueType', 'double');
for k = 1:n
    map(core{k}) = k;
end

edges = zeros(sum(cellfun(@numel, pc)), 4); % 每个输入条目最多产生一条边
numEdges = 0;
firstInput = inf(n, 1); % 从目的端收集，不会丢掉同一 Inport 的其他分支
for k = 1:n
    p = pc{k};
    for j = 1:numel(p)
        % R2023b 的 PortConnectivity：
        %   Type 是端口号字符串（'1','2'…）
        %   有 SrcBlock 的条目 = 输入端口；有 DstBlock 的条目 = 输出端口
        %   SrcPort 是 0 基；Type 中普通数据输入的编号是 1 基。
        s = p(j).SrcBlock;
        iv = str2double(p(j).Type);
        if isempty(s) || s(1) == -1 || isnan(iv) || isempty(p(j).SrcPort), continue; end
        sp = getfullname(s(1));
        ju = p(j).SrcPort(1) + 1;
        if isKey(map, sp) && ju >= 1 && iv >= 1
            numEdges = numEdges + 1;
            edges(numEdges, :) = [map(sp), k, ju, iv];
        elseif isKey(inputNumber, sp)
            firstInput(k) = min(firstInput(k), inputNumber(sp));
        end
    end
end
edges = unique(edges(1:numEdges,:), 'rows');
rootNodes = find(isfinite(firstInput));
[~, ix] = sort(firstInput(rootNodes));
rootNodes = rootNodes(ix);

% ---- 尺寸、端口数及端口相对块顶的实际像素偏移 ----
nIn = zeros(n, 1);    nOut = zeros(n, 1);
inOffset = cell(n, 1); outOffset = cell(n, 1);
inPoint = cell(n, 1); outPoint = cell(n, 1);
inSide = cell(n, 1); outSide = cell(n, 1);
sz = zeros(n, 2);
for k = 1:n
    pos = get_param(core{k}, 'Position');
    sz(k, :) = pos(3:4) - pos(1:2);
    ph = get_param(core{k}, 'PortHandles');
    nIn(k) = numel(ph.Inport);   nOut(k) = numel(ph.Outport);
    inOffset{k}  = portOffsets(ph.Inport, pos(2));
    outOffset{k} = portOffsets(ph.Outport, pos(2));
    [inPoint{k},inSide{k}] = simunanju.layout.portGeometry(ph.Inport,pos);
    [outPoint{k},outSide{k}] = simunanju.layout.portGeometry(ph.Outport,pos);
end

% ---- 控制端口也参与层次和行序，但不进入数据线路由数组 ----
% Enable/Trigger/Reset/IfAction/State/Event/LConn/RConn live in additional
% PortHandles fields rather than PortHandles.Inport.  Ignoring them can make a
% control source look disconnected and strand a long backward loop.  Keep a
% layout-only view with those pins appended; g.edges/routes stay unchanged.
layoutNIn = nIn;
layoutInOffset = inOffset;
layoutInPoint = inPoint;
layoutInSide = inSide;
controlFields = {'Enable','Trigger','State','LConn','RConn','Ifaction','Reset','Event'};
auxEdges = zeros(0,4);
for k = 1:n
    ph = get_param(core{k},'PortHandles');
    pos = get_param(core{k},'Position');
    occurrence = zeros(1,numel(controlFields));
    for j = 1:numel(pc{k})
        entry = pc{k}(j);
        typ = char(string(entry.Type));
        if isempty(typ) || ~isnan(str2double(typ)), continue; end
        sourceBlocks = entry.SrcBlock;
        if isempty(sourceBlocks) || sourceBlocks(1) == -1 || isempty(entry.SrcPort), continue; end
        sp = getfullname(sourceBlocks(1));
        if ~isKey(map,sp), continue; end
        sourcePort = entry.SrcPort(1) + 1;
        if sourcePort < 1 || sourcePort > nOut(map(sp)), continue; end
        fieldIndex = find(strcmpi(controlFields,typ),1);
        if isempty(fieldIndex), continue; end
        handles = ph.(controlFields{fieldIndex});
        occurrence(fieldIndex) = occurrence(fieldIndex) + 1;
        pinIndex = occurrence(fieldIndex);
        if pinIndex > numel(handles) || handles(pinIndex) <= 0, continue; end
        [pt,side] = simunanju.layout.portGeometry(handles(pinIndex),pos);
        if any(~isfinite(pt)), continue; end
        layoutNIn(k) = layoutNIn(k) + 1;
        layoutInOffset{k}(layoutNIn(k),1) = pt(2);
        layoutInPoint{k}(layoutNIn(k),:) = pt;
        layoutInSide{k}(layoutNIn(k),1) = side;
        auxEdges(end+1,:) = [map(sp), k, sourcePort, layoutNIn(k)]; %#ok<AGROW>
    end
end
layoutEdges = [edges; auxEdges];

% ---- 端口块及其对端 ----
portB = allB(isPort);
portInfo = cell(numel(portB), 1);
for k = 1:numel(portB)
    bt  = get_param(portB{k}, 'BlockType');
    pno = str2double(get_param(portB{k}, 'Port'));
    p = get_param(portB{k}, 'PortConnectivity');
    peers = cell(0,1); peerPorts = zeros(0,1);
    for j = 1:numel(p)
        if strcmp(bt, 'Inport')
            blocks = p(j).DstBlock; ports = p(j).DstPort;
        else
            blocks = p(j).SrcBlock; ports = p(j).SrcPort;
        end
        for b = 1:numel(blocks)
            if blocks(b) == -1, continue; end
            peers{end+1,1} = getfullname(blocks(b)); %#ok<AGROW>
            peerPorts(end+1,1) = ports(b) + 1; %#ok<AGROW>
        end
    end
    peer = ''; peerPort = NaN;
    if ~isempty(peers), peer = peers{1}; peerPort = peerPorts(1); end
    portInfo{k} = struct('kind', bt, 'port', pno, 'peer', peer, 'peerPort', peerPort, ...
                         'peers', {peers}, 'peerPorts', peerPorts);
end

G = struct('system', sys, 'blocks', {core}, 'sz', sz, 'edges', edges, ...
           'nIn', nIn, 'nOut', nOut, 'inOffset', {inOffset}, 'outOffset', {outOffset}, ...
           'inPoint', {inPoint}, 'outPoint', {outPoint}, ...
           'inSide', {inSide}, 'outSide', {outSide}, ...
           'auxEdges', auxEdges, 'layoutEdges', layoutEdges, ...
           'layoutNIn', layoutNIn, 'layoutInOffset', {layoutInOffset}, ...
           'layoutInPoint', {layoutInPoint}, 'layoutInSide', {layoutInSide}, ...
           'portBlocks', {portB}, 'portInfo', {portInfo}, 'allBlocks', {allB}, ...
           'rootNodes', rootNodes);
end

function dy = portOffsets(handles, blockTop)
% 保留端口编号；不可用的 Position 留 NaN，由求解器按该端口回退。
dy = NaN(numel(handles), 1);
for j = 1:numel(handles)
    if handles(j) == -1, continue; end
    try
        pt = get_param(handles(j), 'Position');
    catch
        continue  % 无可读的图形位置，只回退这一个端口
    end
    if numel(pt) >= 2 && isfinite(pt(2))
        dy(j) = pt(2) - blockTop;
    end
end
end
