function [state, lines] = readPortMoveGeometry(sys, blocks)
%READPORTMOVEGEOMETRY Snapshot just the pins of moving port blocks and their incident trees.
%   sys and blocks are live handles. state is comparable across captures; lines
%   is a TRANSIENT lookup aligned with state.ends, never a replay address.
%   A supported tree has exactly one root/leaf and no junction. In particular,
%   a moved sink on a branch must not masquerade as an independent signal.
blocks = blocks(:); n = numel(blocks);
state = struct();
state.positions = zeros(n,4);
state.pins = zeros(n,1);             % also track currently disconnected pins
state.numbers = zeros(n,1);
attached = -ones(n,1);
scope = getfullname(sys);
for k = 1:n
    b = blocks(k);
    if ~strcmp(get_param(b,'Parent'),scope) || ~isempty(get_param(b,'MoveFcn'))
        error('simunanju:portMove:UnsupportedBlock', ...
            'Block %.17g is not in the requested layer or has a MoveFcn.',b);
    end
    p = get_param(b,'PortHandles');
    switch get_param(b,'BlockType')
        case 'Inport',  pin = p.Outport; other = rmfield(p,'Outport');
        case 'Outport', pin = p.Inport;  other = rmfield(p,'Inport');
        otherwise, pin = []; other = p;
    end
    if ~isscalar(pin) || pin <= 0 || any(~structfun(@isempty,other))
        error('simunanju:portMove:UnsupportedBlock','Expected a single ordinary signal pin on %s.',getfullname(b));
    end
    state.positions(k,:) = get_param(b,'Position');
    state.pins(k) = pin;
    state.numbers(k) = str2double(get_param(b,'Port'));
    attached(k) = get_param(pin,'Line');
end
% -1 on a block's pin is a valid disconnected block. A half-connected line
% is NOT a disconnected block. Reject it (and all branched trees) before moves.
lines = unique(attached(attached ~= -1));
lines = lines(:); m = numel(lines);
ends = zeros(m,2); anchors = zeros(m,4); points = cell(m,1);
for j = 1:m
    line = lines(j);
    if ~strcmp(get_param(line,'Parent'),scope) || get_param(line,'LineParent') ~= -1 || ...
            any(get_param(line,'LineChildren') > 0)
        error('simunanju:portMove:UnsupportedTree', ...
            'Cannot replay a shared junction or an out-of-scope line (handle %.17g).',line);
    end
    s = get_param(line,'SrcPortHandle'); d = get_param(line,'DstPortHandle');
    if ~isscalar(s) || ~isscalar(d) || s <= 0 || d <= 0 || ...
            ~strcmpi(get_param(s,'PortType'),'outport') || ~strcmpi(get_param(d,'PortType'),'inport') || ...
            get_param(s,'Line') ~= line || get_param(d,'Line') ~= line
        error('simunanju:portMove:UnsupportedTree','Expected two connected data pins on line %.17g.',line);
    end
    ends(j,:) = [s d];              % source tree + receiving pin, not line order or XY
    anchors(j,:) = [reshape(get_param(s,'Position'),1,2), reshape(get_param(d,'Position'),1,2)];
    pts = get_param(line,'Points');
    if ~isnumeric(pts) || ~isreal(pts) || ~ismatrix(pts) || size(pts,2) ~= 2 || ...
            size(pts,1) < 2 || any(~isfinite(pts(:)))
        error('simunanju:portMove:UnsupportedPoints','Cannot snapshot Points on line %.17g.',line);
    end
    points{j} = pts;                 % keep both actual tips, all bends, stubs and their order
end
[state.ends,order] = sortrows(ends);
state.anchors = anchors(order,:);
state.points = points(order);
lines = lines(order);
end
