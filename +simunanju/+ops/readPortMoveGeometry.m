function [state, lines] = readPortMoveGeometry(sys, blocks)
%READPORTMOVEGEOMETRY Snapshot just the pins of moving port blocks and their incident trees.
%   ends/anchors are per leaf. Lines and points are per physical segment,
%   keyed by depth, source and all downstream pins. Handles are transient.
%   A selected leaf always includes its entire tree and all stationary peers.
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
% is NOT a disconnected block. Visit each root just once, even for a
% selected source and multiple selected leaves on the same signal.
roots=unique(attached(attached~=-1));
for k=1:numel(roots)
    parent=get_param(roots(k),'LineParent');
    while parent>0,roots(k)=parent;parent=get_param(parent,'LineParent');end
end
lines=unique(roots(:)); depth=zeros(size(lines)); drivers=zeros(size(lines));
ends=zeros(0,2); anchors=zeros(0,4); keys=strings(0,1); points=cell(0,1);
labels=strings(0,1); j=0;
while j<numel(lines)
    j=j+1; line=lines(j); parent=get_param(line,'LineParent');
    assert(strcmp(get_param(line,'Parent'),scope),'simunanju:portMove:UnsupportedTree', ...
        'An incident line leaves the selected layer.');
    if parent<0
        src=get_param(line,'SrcPortHandle');
        assert(isscalar(src) && src>0 && strcmpi(get_param(src,'PortType'),'outport') && get_param(src,'Line')==line, ...
            'simunanju:portMove:UnsupportedTree','Expected a connected data source.');
    else
        src=drivers(find(lines(1:j-1)==parent,1));
    end
    drivers(j,1)=src; %#ok<AGROW>
    dst=sort(get_param(line,'DstPortHandle')); dst=dst(:);
    children=get_param(line,'LineChildren'); children=children(children>0);
    assert(~isempty(dst) && all(dst>0),'simunanju:portMove:UnsupportedTree','Dangling branch.');
    if isempty(children)
        assert(isscalar(dst) && strcmpi(get_param(dst,'PortType'),'inport') && get_param(dst,'Line')==line, ...
            'simunanju:portMove:UnsupportedTree','Expected a connected data sink.');
        ends(end+1,:)=[src dst]; %#ok<AGROW>
        anchors(end+1,:)=[reshape(get_param(src,'Position'),1,2) reshape(get_param(dst,'Position'),1,2)]; %#ok<AGROW>
    else
        lines=[lines;children(:)]; depth=[depth;repmat(depth(j)+1,numel(children),1)]; %#ok<AGROW>
    end
    keys(j,1)=sprintf('%05d|%s',depth(j),sprintf('%.17g,',[src;dst]));
    labels(j,1)=string(jsonencode({get_param(line,'Name'),get_param(line,'Tag'),get_param(line,'Description')}));
    pts=get_param(line,'Points');
    assert(isnumeric(pts) && isreal(pts) && ismatrix(pts) && size(pts,2)==2 && size(pts,1)>=2 && all(isfinite(pts(:))), ...
        'simunanju:portMove:UnsupportedPoints','Cannot snapshot Points on line %.17g.',line);
    points{j,1}=pts;
end
assert(numel(unique(keys))==numel(lines),'simunanju:portMove:UnsupportedTree','Cannot identify incident segments.');
[state.ends,order]=sortrows(ends); state.anchors=anchors(order,:);
state.branched=any(depth>0);
if state.branched,[~,order]=sort(keys);end  % otherwise retain numeric pin order
state.keys=keys(order); state.labels=labels(order); state.points=points(order); lines=lines(order);
end
